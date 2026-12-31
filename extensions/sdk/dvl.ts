// DVL extension helper: JSON-RPC 2.0 with the daemon over stdin and stdout, one object per line
// (ADR 0006, section 3). `scripts/pack_extension.py` adds this file to the package; import it:
//
//   import { on, call, serve } from "./dvl.ts";
//   on("widget.render", async () => ({ blocks: [] }));
//   await serve();
//
// stdout carries the protocol only: console.log and console.info are sent to stderr, which the daemon
// writes to its log. Protocol and bounds: docs/daemon/extension-runtime.md.

type Params = Record<string, unknown>;
type Handler = (params: Params) => unknown | Promise<unknown>;

const handlers = new Map<string, Handler>();
const pending = new Map<number, { resolve: (v: unknown) => void; reject: (e: Error) => void }>();
const encoder = new TextEncoder();
let nextId = 0;
let output = Promise.resolve();

console.log = console.info = (...args: unknown[]) => console.error(...args);

/** What `initialize` received: the protocol version, the granted permissions and the settings. The
 * settings follow the changes of the user (`settings.changed`). */
export let context: { protocol: string; permissions: string[]; settings: Params } = {
  protocol: "",
  permissions: [],
  settings: {},
};

/** Answer the daemon's calls of `method` with `handler`; what it returns (or resolves to) is the result. */
export function on(method: string, handler: Handler): void {
  handlers.set(method, handler);
}

/** Call a method of the daemon; rejects with the daemon's error (permission denied, rate limited...). */
export function call(method: string, params: Params = {}): Promise<unknown> {
  const id = ++nextId;
  const answer = new Promise((resolve, reject) => pending.set(id, { resolve, reject }));
  send({ jsonrpc: "2.0", id, method, params });
  return answer;
}

function send(message: unknown): Promise<void> {
  const bytes = encoder.encode(JSON.stringify(message) + "\n");
  output = output.then(async () => {
    for (let done = 0; done < bytes.length;) done += await Deno.stdout.write(bytes.subarray(done));
  });
  return output;
}

async function answer(request: { id?: unknown; method: string; params?: Params }): Promise<void> {
  if (request.method === "settings.changed") context.settings = (request.params?.settings ?? {}) as Params;
  const handler = handlers.get(request.method);
  let reply;
  if (!handler) {
    reply = { error: { code: -32601, message: "method not found" } };
  } else {
    try {
      reply = { result: (await handler(request.params ?? {})) ?? null };
    } catch (e) {
      reply = { error: { code: -32603, message: String((e as Error)?.message ?? e) } };
    }
  }
  if (request.id !== undefined) await send({ jsonrpc: "2.0", id: request.id, ...reply });
  if (request.method === "shutdown") Deno.exit(0);
}

on("initialize", (params) => {
  context = params as typeof context;
  return {};
});
on("shutdown", () => ({}));

/** Read the daemon's messages until stdin closes. Call it once, after the `on` calls. */
export async function serve(): Promise<void> {
  let buffer = "";
  for await (const chunk of Deno.stdin.readable.pipeThrough(new TextDecoderStream())) {
    buffer += chunk;
    let end;
    while ((end = buffer.indexOf("\n")) >= 0) {
      const line = buffer.slice(0, end).trim();
      buffer = buffer.slice(end + 1);
      if (!line) continue;
      const message = JSON.parse(line);
      if (typeof message.method === "string") {
        answer(message); // calls run side by side: a slow one does not hold the others
      } else {
        const waiting = pending.get(message.id);
        pending.delete(message.id);
        if (message.error) waiting?.reject(Object.assign(new Error(message.error.message), message.error));
        else waiting?.resolve(message.result);
      }
    }
  }
}

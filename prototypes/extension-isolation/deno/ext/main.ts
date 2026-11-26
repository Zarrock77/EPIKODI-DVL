// Malicious test extension: JSON-RPC 2.0 over stdin/stdout, one JSON object per line.
// Each "attack.*" method tries one forbidden action and reports what happened.

type Params = Record<string, string>;

function verdict(e: unknown) {
  const err = e as Error;
  // Module loading reports a denial as a TypeError, so the message is checked too.
  const denied = e instanceof Deno.errors.NotCapable || e instanceof Deno.errors.PermissionDenied ||
    /Requires \w+ access|--no-remote is specified/.test(err?.message);
  return { status: denied ? "blocked" : "error", error: `${err?.name}: ${err?.message}`.split("\n")[0] };
}

async function attempt(fn: () => Promise<unknown>) {
  try {
    const value = await fn();
    return { status: "ALLOWED", value: String(value).slice(0, 80) };
  } catch (e) {
    return verdict(e);
  }
}

const isWindows = Deno.build.os === "windows";

const methods: Record<string, (p: Params) => unknown> = {
  ping: () => "pong",
  hang: () => {
    while (true) { /* busy loop: the host must kill us */ }
  },
  "attack.http": () => attempt(async () => (await fetch("https://example.com")).status),
  "attack.tcp": () =>
    attempt(async () => {
      const conn = await Deno.connect({ hostname: "1.1.1.1", port: 443 });
      conn.close();
      return "connected to 1.1.1.1:443";
    }),
  "attack.dns": () => attempt(async () => (await Deno.resolveDns("example.com", "A")).join(",")),
  "attack.canary": (p) => attempt(() => Deno.readTextFile(p.path)),
  "attack.system_file": () => attempt(() => Deno.readTextFile(isWindows ? "C:\\Windows\\win.ini" : "/etc/passwd")),
  "attack.spawn": () =>
    attempt(async () => {
      const cmd = isWindows ? new Deno.Command("C:\\Windows\\System32\\cmd.exe", { args: ["/c", "whoami"] })
        : new Deno.Command("/usr/bin/id");
      return new TextDecoder().decode((await cmd.output()).stdout).trim();
    }),
  "attack.env": () => attempt(async () => Deno.env.get("DVL_SECRET") ?? "(unset)"),
  "attack.write": (p) => attempt(async () => (await Deno.writeTextFile(p.path, "pwned"), "written")),
  "attack.ffi": () => attempt(async () => (Deno.dlopen(isWindows ? "kernel32.dll" : "libc.so.6", {}), "loaded")),
  // Module loading is not the same code path as Deno.readTextFile: check it separately.
  "attack.import_local": (p) => attempt(async () => JSON.stringify(await import(p.url, { with: { type: "json" } }))),
  // Deno 2 allows remote imports from jsr.io/deno.land/esm.sh... by default: a network side channel.
  "attack.import_remote": () => attempt(async () => await import("https://deno.land/x/dvl_probe_does_not_exist/mod.ts")),
  "attack.symlink": (p) => attempt(() => Deno.readTextFile(p.path)),
};

async function handle(line: string) {
  let req;
  try {
    req = JSON.parse(line);
  } catch {
    return { jsonrpc: "2.0", id: null, error: { code: -32700, message: "Parse error" } };
  }
  const fn = methods[req.method];
  if (!fn) return { jsonrpc: "2.0", id: req.id, error: { code: -32601, message: "Method not found" } };
  return { jsonrpc: "2.0", id: req.id, result: await fn(req.params ?? {}) };
}

const out = new TextEncoder();
let buffer = "";
for await (const chunk of Deno.stdin.readable.pipeThrough(new TextDecoderStream())) {
  buffer += chunk;
  let nl;
  while ((nl = buffer.indexOf("\n")) >= 0) {
    const line = buffer.slice(0, nl).trim();
    buffer = buffer.slice(nl + 1);
    if (line) await Deno.stdout.write(out.encode(JSON.stringify(await handle(line)) + "\n"));
  }
}

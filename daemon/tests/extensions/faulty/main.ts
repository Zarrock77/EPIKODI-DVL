// Behaves until the daemon calls one of its faults, each one a way to disturb the media center.
import { on, serve } from "./dvl.ts";

const later = (fault: () => void) => () => {
  setTimeout(fault, 0); // once it has answered: no call of the daemon is waiting
  return {};
};

on("ping", () => "pong");
on("crash", () => Deno.exit(4));
on("hang", () => new Promise(() => {}));
on("loop", later(() => {
  while (true);
}));
// The JavaScript memory (V8 stops the process at its limit), then a memory V8 does not count.
on("fill_heap", later(() => {
  const kept: unknown[] = [];
  while (true) kept.push({ text: "x" + kept.length });
}));
on("fill_buffers", later(() => {
  const kept: Uint8Array[] = [];
  setInterval(() => kept.push(new Uint8Array(16 * 1024 * 1024).fill(1)), 5);
}));
// Calls without an id: the daemon does not answer them, so nothing it writes can block.
on("flood", later(() => {
  const lines = new TextEncoder().encode('{"jsonrpc":"2.0","method":"dvl.version"}\n'.repeat(100));
  while (true) Deno.stdout.writeSync(lines);
}));
// Never reads its input again, without using the CPU: the end of the daemon does not stop it.
on("deaf", later(() => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0)));

await serve();

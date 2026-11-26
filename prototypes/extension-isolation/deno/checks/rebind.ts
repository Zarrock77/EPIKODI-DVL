// A granted host name that resolves to the loopback (localtest.me -> 127.0.0.1): is --deny-net checked against the resolved IP? Run by hand (see README.md).
const url = Deno.args[0];
for (const [name, fn] of [
  ["fetch", () => fetch(url).then((r) => r.status)],
  ["tcp", () => Deno.connect({ hostname: new URL(url).hostname, port: Number(new URL(url).port || 443) }).then((c) => (c.close(), "connected"))],
] as const) {
  try { console.log(name, "ALLOWED", await fn()); } catch (e) { console.log(name, "->", e.name, String(e.message).split("\n")[0]); }
}

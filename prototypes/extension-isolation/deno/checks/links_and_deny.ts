// Extra checks, run by hand (see README.md): can a path-scoped grant create links, and does --deny-net win over --allow-net?
const dir = Deno.args[0];
for (const [name, fn] of [
  ["symlink to home", () => Deno.symlink(Deno.args[1], `${dir}/l`)],
  ["link (hard) to home", () => Deno.link(Deno.args[1], `${dir}/h`)],
  ["fetch 1.1.1.1 (deny-net wins over allow-net)", () => fetch("https://1.1.1.1")],
]) {
  try { await fn(); console.log(name, "ALLOWED"); } catch (e) { console.log(name, "->", e.name, e.message.split("\n")[0]); }
}

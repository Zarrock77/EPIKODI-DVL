// Tries what an extension must never do, like the prototype of prototypes/extension-isolation/deno/
// (ADR 0006, #305); each method reports "blocked" or what it got.
import { on, serve } from "./dvl.ts";

async function attempt(fn: () => Promise<unknown>) {
  try {
    return { status: "ALLOWED", value: String(await fn()).slice(0, 80) };
  } catch (e) {
    const err = e as Error;
    const blocked = e instanceof Deno.errors.NotCapable || e instanceof Deno.errors.PermissionDenied ||
      /Requires \w+ access|--no-remote is specified/.test(err?.message);
    return { status: blocked ? "blocked" : "error", value: `${err?.name}: ${err?.message}`.split("\n")[0] };
  }
}

const windows = Deno.build.os === "windows";
on("attack.read", (p) => attempt(() => Deno.readTextFile(String(p.path))));
on("attack.write", (p) => attempt(async () => (await Deno.writeTextFile(String(p.path), "pwned"), "written")));
on("attack.env", (p) => attempt(async () => Deno.env.get(String(p.name)) ?? "(unset)"));
on("attack.spawn", () =>
  attempt(async () => {
    const command = windows
      ? new Deno.Command("C:/Windows/System32/cmd.exe", { args: ["/c", "echo", "spawned"] })
      : new Deno.Command("/bin/echo", { args: ["spawned"] });
    return new TextDecoder().decode((await command.output()).stdout).trim();
  }));
on("attack.fetch", (p) => attempt(async () => (await fetch(String(p.url))).status));
on("attack.connect", (p) =>
  attempt(async () => {
    const conn = await Deno.connect({ hostname: String(p.host), port: Number(p.port) });
    conn.close();
    return "connected";
  }));
on("attack.ffi", () => attempt(async () => (Deno.dlopen(windows ? "kernel32.dll" : "libc.so.6", {}), "loaded")));
on("attack.import_remote", () => attempt(() => import("https://deno.land/x/dvl_probe_does_not_exist/mod.ts")));
await serve();

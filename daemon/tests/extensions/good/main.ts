// A well-behaved extension for the lifecycle tests (tests/test_extension_lifecycle.py).
import { call, context, on, serve } from "./dvl.ts";

on("echo", (params) => params);
on("context", () => context);
on("data.write", async (params) => (await Deno.writeTextFile("note.txt", String(params.text)), "written"));
on("data.read", () => Deno.readTextFile("note.txt"));
// Calls a method of the daemon and reports the answer or the error code.
on("ask", async (params) => {
  try {
    return { result: await call(String(params.method), (params.params ?? {}) as Record<string, unknown>) };
  } catch (e) {
    return { error: (e as { code?: number }).code, data: (e as { data?: unknown }).data };
  }
});
on("flood", async (params) => {
  const codes = await Promise.all(
    Array.from({ length: Number(params.count) }, () => call("dvl.version").then(() => 0, (e) => e.code)),
  );
  return codes;
});
on("big", (params) => "x".repeat(Number(params.size)));
on("hang", () => new Promise(() => {}));
await serve();

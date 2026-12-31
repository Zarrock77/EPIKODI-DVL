// The extension of tests/test_extension_permissions.py: it notes every message of the daemon, and makes
// the calls it is told to.
import { call, on, serve } from "./dvl.ts";

const asked: string[] = [];

function note(method: string, answer: unknown = {}) {
  on(method, () => {
    asked.push(method);
    return answer;
  });
}

note("initialize");
note("settings.changed");
note("source.list", { videos: [], next_cursor: null });
note("metadata.search", { candidates: [] });
note("widget.render", {
  refresh_seconds: 900,
  blocks: [
    { type: "text", style: "title", text: "Probe" },
    { type: "action", id: "go", label: "Go" },
  ],
});
note("widget.action");
for (const event of ["started", "paused", "resumed", "stopped"]) note(`playback.${event}`);

on("asked", () => asked);

/** The answer to each of `calls`, a list of [method, parameters]: `{result}` or `{error}`. */
on("try", async ({ calls }) => {
  const answers = [];
  for (const [method, params] of calls as [string, Record<string, unknown>][]) {
    try {
      answers.push({ result: await call(method, params) });
    } catch (e) {
      const { code, data } = e as { code: number; data?: unknown };
      answers.push({ error: { code, data } });
    }
  }
  return answers;
});

/** Holds the whole process, as a long computation does, until the file `go` is in its data folder. */
on("hold", () => {
  const pause = new Int32Array(new SharedArrayBuffer(4));
  while (true) {
    try {
      Deno.statSync("go");
      return {};
    } catch {
      Atomics.wait(pause, 0, 0, 20);
    }
  }
});

await serve();

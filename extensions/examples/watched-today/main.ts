import { context, on, serve } from "./dvl.ts";

const FILE = "watched.json"; // in the data folder of the extension
let day = midnight(); // the day that is counted, as the time it started
let watched = 0; // the time played that day, in milliseconds
let since: number | null = null; // when the video that plays was started or resumed

try {
  ({ day, watched } = JSON.parse(Deno.readTextFileSync(FILE)));
} catch {
  // The first start: there is no file yet.
}

function midnight(): number {
  return new Date().setHours(0, 0, 0, 0);
}

/** Adds the time played since the last count. Each day starts from zero. */
function count() {
  const today = midnight();
  if (day !== today) [day, watched] = [today, 0];
  if (since !== null) {
    const now = Date.now();
    watched += now - Math.max(since, today);
    since = now;
  }
  Deno.writeTextFileSync(FILE, JSON.stringify({ day, watched }));
}

function play() {
  count();
  since = Date.now();
}

function pause() {
  count();
  since = null;
}

on("playback.started", play);
on("playback.resumed", play);
on("playback.paused", pause);
on("playback.stopped", pause);
on("shutdown", count);

/** 78 is « 1 h 18 min ». */
function duration(minutes: number): string {
  const hours = Math.floor(minutes / 60);
  return hours ? `${hours} h ${minutes % 60} min` : `${minutes} min`;
}

on("widget.render", () => {
  count();
  const minutes = Math.floor(watched / 60_000);
  const left = Math.round(Number(context.settings.limit)) - minutes;
  return {
    refresh_seconds: 60,
    blocks: [
      { type: "text", style: "title", text: "Watched today" },
      { type: "value", label: "Total", value: duration(minutes) },
      { type: "text", style: "body", text: left > 0 ? `${duration(left)} left` : "You reached your limit" },
    ],
  };
});

await serve();

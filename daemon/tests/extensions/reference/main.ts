// The examples of docs/extensions/api-reference.md, run by tests/test_extension_reference.py, which also
// checks that every TypeScript block of the page is in this file, character for character.
import { call, context, on, serve } from "./dvl.ts";

// --- Start and stop -------------------------------------------------------------------------

function greeting() {
  const allowed = context.permissions.includes("library.read");
  return { protocol: context.protocol, allowed, text: String(context.settings.greeting) };
}

on("shutdown", async () => {
  await Deno.writeTextFile("last-stop.txt", new Date().toISOString());
  return {};
});

// --- Calls of the extension -----------------------------------------------------------------

async function protocolVersion() {
  const { protocol } = (await call("dvl.version")) as { protocol: string };
  return protocol;
}

async function findSeries() {
  const { items, total } = (await call("library.search", { query: "office", kind: "series", limit: 10 })) as {
    items: { kind: "movie" | "series"; id: number; title: string; year: number | null }[];
    total: number;
  };
  return { titles: items.map((item) => item.title), total };
}

async function describeFirst() {
  const { items } = (await call("library.search", { query: "alien" })) as {
    items: { kind: "movie" | "series"; id: number }[];
  };
  if (items.length === 0) return null;
  const { title, year, genres, attribution } = (await call("library.get", {
    kind: items[0].kind,
    id: items[0].id,
  })) as { title: string; year: number | null; genres: string[]; attribution: string | null };
  return { title, year, genres, attribution };
}

async function pauseResumeStop() {
  await call("player.pause");
  await call("player.resume");
  await call("player.stop");
}

async function goBack() {
  await call("player.seek", { delta_ms: -30_000 }); // or { position_ms: 60_000 }
}

async function quieter() {
  await call("player.volume", { delta: -10 }); // or { level: 30 }, or { muted: true }
}

async function pauseIfPossible() {
  try {
    await call("player.pause");
    return "paused";
  } catch (e) {
    const { code, data } = e as { code: number; data?: { code?: string; permission?: string } };
    if (code === -32001) return `missing permission ${data?.permission}`;
    if (code === -32003) return `not now: ${data?.code}`;
    throw e;
  }
}

// --- Calls of the daemon --------------------------------------------------------------------

const CATALOGUE = [
  {
    id: "big-buck-bunny",
    title: "Big Buck Bunny",
    url: "https://videos.example.org/big-buck-bunny.mp4",
    license: "CC BY 3.0",
    author: "Blender Foundation",
    year: 2008,
    age_rating: 0,
  },
  {
    id: "sintel",
    title: "Sintel",
    url: "https://videos.example.org/sintel.mp4",
    license: "CC BY 3.0",
    author: "Blender Foundation",
    year: 2010,
  },
];

on("source.list", ({ cursor }) => {
  const start = Number(cursor ?? 0);
  const next = start + 100; // at most 100 videos in a page
  return {
    videos: CATALOGUE.slice(start, next),
    next_cursor: next < CATALOGUE.length ? String(next) : null,
  };
});

on("metadata.search", ({ kind, title }) => {
  const found = kind === "movie" ? CATALOGUE.filter((film) => film.title === title) : [];
  return {
    candidates: found.map(({ title, year }) => ({ title, year, overview: `${title}, a film of ${year}.` })),
    attribution: "Film data from Example Films.",
  };
});

on("playback.started", ({ title, kind, duration_ms }) => console.log("started", title, kind, duration_ms));
on("playback.paused", ({ position_ms }) => console.log("paused at", position_ms));
on("playback.resumed", ({ position_ms }) => console.log("resumed at", position_ms));
on("playback.stopped", ({ reason, position_ms }) => console.log("stopped:", reason, position_ms));
on("settings.changed", () => console.log("greeting is now", context.settings.greeting));

const CITIES = ["Lyon", "Paris"];
let city = 0;

on("widget.render", ({ settings }) => {
  const { greeting } = settings as { greeting: string };
  return {
    refresh_seconds: 900,
    blocks: [
      { type: "text", style: "title", text: CITIES[city] },
      { type: "text", style: "body", text: greeting },
      { type: "icon", name: "sun", label: "Sunny" },
      { type: "value", label: "Temperature", value: "14", unit: "°C" },
      { type: "action", id: "next-city", label: "Next city" },
    ],
  };
});

on("widget.action", ({ id }) => {
  if (id === "next-city") city = (city + 1) % CITIES.length;
  return {};
});

// --- For the test only ----------------------------------------------------------------------

const EXAMPLES: Record<string, () => unknown> = {
  greeting,
  protocolVersion,
  findSeries,
  describeFirst,
  pauseResumeStop,
  goBack,
  quieter,
  pauseIfPossible,
};
on("run", ({ example }) => EXAMPLES[String(example)]());

await serve();

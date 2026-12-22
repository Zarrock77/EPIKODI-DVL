// A metadata extension for the tests: it knows two films and one series that the fake TMDB does not.
import { on, serve } from "./dvl.ts";

const KNOWN: Record<string, unknown[]> = {
  "movie Nothing Like It": [
    { title: "Nothing Like It", year: 2021, overview: "The remake." },
    {
      title: "Nothing Like It",
      year: 2001,
      overview: "A film from the extension.",
      age_rating: 12,
      rating: 7.5,
      genres: ["Drama"],
      cast: [{ name: "Ann Actor", character: "Herself" }, { name: "Bob Player" }],
      poster: "https://videos.example.org/nothing.png",
    },
  ],
  "movie Late Film": [{ title: "Late Film", year: 1999, overview: "Found later." }],
  "series Unknown Show": [{ title: "Unknown Show", overview: "A show from the extension." }],
};

on("metadata.search", ({ kind, title }) => ({
  candidates: KNOWN[`${kind} ${title}`] ?? [],
  attribution: "Data from Example Films.",
}));

await serve();

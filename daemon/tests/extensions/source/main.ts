// A source extension for the tests. The first listing has two pages, one invalid video and one on a
// host that was not accepted; the second has lost "two"; the third fails.
import { on, serve } from "./dvl.ts";

const video = (id: string, more: Record<string, unknown> = {}) => ({
  id,
  title: `Video ${id}`,
  url: `https://videos.example.org/${id}.mp4`,
  license: "CC BY 4.0",
  author: "Blender Foundation",
  ...more,
});

let listings = 0;
on("source.list", async ({ cursor }) => {
  if (cursor === null) {
    listings = Number(await Deno.readTextFile("listings").catch(() => "0")) + 1;
    await Deno.writeTextFile("listings", String(listings));
    if (listings === 3) throw new Error("the catalogue is down");
    const one = video("one", {
      year: 2008,
      duration_ms: 596000,
      synopsis: "A rabbit.",
      age_rating: 0,
      poster: "https://videos.example.org/one.png",
    });
    return { videos: [one, video("untitled", { title: "" })], next_cursor: "2" };
  }
  const second = [video("elsewhere", { url: "https://other.example.org/a.mp4" })];
  return { videos: listings === 1 ? [video("two"), ...second] : second, next_cursor: null };
});

await serve();

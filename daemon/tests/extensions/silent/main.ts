// Never answers initialize: the daemon must kill it after its timeout and install nothing.
import { on, serve } from "./dvl.ts";

on("initialize", () => new Promise(() => {}));
await serve();

import { createIncidentHandler } from "./feed.mjs";
Deno.serve(createIncidentHandler({get: (key: string) => Deno.env.get(key)}));

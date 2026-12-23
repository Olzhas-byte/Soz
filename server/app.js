// POST /v1/tasks {"note": "..."} -> {"tasks": [{"title", "when", "alarm", "list"}]}
// The note is passed on to Claude and forgotten: it is never stored or written to the log.
import { createServer } from "node:http";
import { Unusable } from "./tasks.js";

const MAX_CHARACTERS = 12_000;
const MAX_BYTES = 64 * 1024;

async function body(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > MAX_BYTES) return null;
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString("utf8");
}

function noteIn(text) {
  try {
    const { note } = JSON.parse(text);
    return typeof note === "string" ? note.trim() : null;
  } catch {
    return null;
  }
}

export function makeServer({ findTasks, limits, log = console.log }) {
  async function handle(request) {
    const { pathname } = new URL(request.url, "http://localhost");
    if (request.method === "GET" && pathname === "/health") return [200, { ok: true }];
    if (pathname !== "/v1/tasks") return [404, { error: "not_found" }];
    if (request.method !== "POST") return [405, { error: "method" }];

    const text = await body(request);
    const note = text === null ? null : noteIn(text);
    if (text === null || (note && note.length > MAX_CHARACTERS)) return [413, { error: "too_long" }];
    if (note === null) return [400, { error: "bad_request" }];
    if (!note) return [200, { tasks: [] }];
    // Railway puts the caller's address here.
    const address = request.headers["x-real-ip"] ?? request.socket.remoteAddress ?? "";
    if (!limits.allows(address)) return [429, { error: "limit" }];

    const started = Date.now();
    try {
      const { tasks, cost } = await findTasks(note);
      limits.spend(cost);
      log(`tasks ok ${Date.now() - started}ms $${cost.toFixed(6)}`);
      return [200, { tasks }];
    } catch (error) {
      limits.spend(error.cost ?? 0);
      // Only the kind of the error: messages may quote the note.
      log(`tasks failed ${error.constructor.name} ${error.status ?? (error instanceof Unusable ? error.message : "")}`);
      return error instanceof Unusable ? [422, { error: "unusable" }] : [503, { error: "unavailable" }];
    }
  }

  return createServer(async (request, response) => {
    let status = 500;
    let answer = { error: "server" };
    try {
      [status, answer] = await handle(request);
    } catch (error) {
      log(`request failed ${error.constructor.name}`);
    }
    response.writeHead(status, {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
      // The rest of a body that is too long is not read.
      ...(status === 413 ? { connection: "close" } : {}),
    });
    response.end(JSON.stringify(answer));
  });
}

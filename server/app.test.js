import assert from "node:assert/strict";
import { after, test } from "node:test";
import { makeServer } from "./app.js";
import { Limits } from "./limits.js";
import { Unusable } from "./tasks.js";

const servers = [];
after(() => servers.forEach((server) => server.close()));

async function start(options) {
  const lines = [];
  const server = makeServer({ limits: new Limits(), log: (line) => lines.push(line), ...options });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  servers.push(server);
  const url = `http://127.0.0.1:${server.address().port}`;
  const send = (body, headers = {}) => fetch(`${url}/v1/tasks`, { method: "POST", body, headers });
  return { url, lines, ask: (note, headers) => send(JSON.stringify({ note }), headers), send };
}
const task = { title: "Купить молоко", when: "", alarm: false, list: "shopping" };

test("gives the tasks and never logs the note", async () => {
  const { ask, lines } = await start({ findTasks: async () => ({ tasks: [task], cost: 0.0001 }) });
  const response = await ask("Купить секретное молоко");
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { tasks: [task] });
  assert.ok(!lines.join().includes("секретное"));
});

test("an empty note costs nothing", async () => {
  const { ask } = await start({ findTasks: () => assert.fail("asked") });
  assert.deepEqual(await (await ask("  ")).json(), { tasks: [] });
});

test("refuses what is not a note", async () => {
  const { url, ask, send } = await start({ findTasks: () => assert.fail("asked") });
  assert.equal((await send("nonsense")).status, 400);
  assert.equal((await send("null")).status, 400);
  assert.equal((await send(JSON.stringify({ note: 5 }))).status, 400);
  assert.equal((await ask("а".repeat(12_001))).status, 413);
  assert.equal((await fetch(url)).status, 404);
  assert.equal((await fetch(`${url}/health`)).status, 200);
});

test("errors do not leak the note", async () => {
  const { ask, lines } = await start({ findTasks: async (note) => { throw new Error(note); } });
  const response = await ask("тайна");
  assert.equal(response.status, 503);
  assert.ok(!(await response.text()).includes("тайна") && !lines.join().includes("тайна"));
  const refused = await start({ findTasks: async () => { throw new Unusable("refusal"); } });
  assert.equal((await refused.ask("x")).status, 422);
});

test("one address cannot ask without end, others still can", async () => {
  const { ask } = await start({ findTasks: async () => ({ tasks: [], cost: 0 }), limits: new Limits({ perTenMinutes: 2 }) });
  const statuses = [];
  for (let i = 0; i < 3; i += 1) statuses.push((await ask("x", { "x-real-ip": "1.1.1.1" })).status);
  assert.deepEqual(statuses, [200, 200, 429]);
  assert.equal((await ask("x", { "x-real-ip": "2.2.2.2" })).status, 200);
});

test("the daily budget stops everybody until tomorrow", () => {
  let time = Date.UTC(2026, 11, 23, 12);
  const limits = new Limits({ dollarsPerDay: 0.5, now: () => time });
  assert.ok(limits.allows("a"));
  limits.spend(0.5);
  assert.ok(!limits.allows("b"));
  time += 24 * 3600_000;
  assert.ok(limits.allows("b"));
});

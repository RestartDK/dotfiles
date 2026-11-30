import test from "node:test";
import assert from "node:assert/strict";
import { pathToFileURL } from "node:url";

const source = process.env.HC_SESSION_EXTENSION ? pathToFileURL(process.env.HC_SESSION_EXTENSION) : new URL("../config/pi/agent/extensions/hc-session.ts", import.meta.url);
const { default: install } = await import(source.href);
function fixture(enabled = true) {
  const previous = process.env.HC_TERMINAL_ID, handlers = new Map(), calls = [], warnings = [];
  let file = "/sessions/one.jsonl", failure = false;
  try {
    if (enabled) process.env.HC_TERMINAL_ID = "tfixture"; else delete process.env.HC_TERMINAL_ID;
    install({ on: (name, callback) => handlers.set(name, callback), exec: async (...args) => { calls.push(args); if (failure) throw new Error("hc unavailable"); return { code: 0 }; } });
  } finally {
    if (previous === undefined) delete process.env.HC_TERMINAL_ID; else process.env.HC_TERMINAL_ID = previous;
  }
  const context = { sessionManager: { getSessionFile: () => file, getSessionId: () => "session-id" }, hasUI: true, ui: { notify: (...args) => warnings.push(args) } };
  return { handlers, calls, warnings, publish: name => handlers.get(name)?.({}, context), file: value => { file = value; }, fail: value => { failure = value; } };
}
test("outside hc there are no hooks or subprocesses", () => {
  const f = fixture(false);
  assert.equal(f.handlers.size, 0);
  assert.equal(f.calls.length, 0);
});
test("session start and settle publish an own exact reference once, with another publish on session switch", async () => {
  const f = fixture();
  await f.publish("session_start");
  await f.publish("agent_settled");
  assert.deepEqual(f.calls, [["hc", ["label", "tfixture", "pi.session.file=/sessions/one.jsonl", "pi.session.id=session-id"], { timeout: 3000 }]]);
  f.file("/sessions/cat's ; literal.jsonl");
  await f.publish("session_start");
  assert.equal(f.calls.length, 2);
  assert.equal(f.calls[1][1][2], "pi.session.file=/sessions/cat's ; literal.jsonl");
});
test("an unavailable hc cannot break startup, and settle retries after failure", async () => {
  const f = fixture();
  f.fail(true);
  await assert.doesNotReject(() => f.publish("session_start"));
  assert.equal(f.warnings.length, 1);
  f.fail(false);
  await f.publish("agent_settled");
  await f.publish("agent_settled");
  assert.equal(f.calls.length, 2);
});
test("sessions without a persistent file do not publish a made-up reference", async () => {
  const f = fixture();
  f.file(undefined);
  await f.publish("session_start");
  assert.equal(f.calls.length, 0);
});

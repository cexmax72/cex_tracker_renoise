// Server MCP contro un finto Renoise.
import { test, after } from "node:test";
import assert from "node:assert/strict";
import net from "node:net";
import { spawn } from "node:child_process";
import readline from "node:readline";

const received = [];
let connections = 0;
let undoCalls = 0;
const fake = net.createServer((socket) => {
  connections += 1;
  socket.on("error", () => {});
  socket.on("data", (data) => {
    const request = JSON.parse(data);
    received.push(request);
    if (request.command === "transport") return socket.destroy();
    const reply = request.command === "sequence" ? { ok: false, error: "prova" }
      : request.command === "undo" ? { ok: true, result: { done: undoCalls++ ? 1 : 0 } }
      : { ok: true, result: "è ".repeat(50_000) };
    socket.write(JSON.stringify(reply) + "\n");
  });
});
await new Promise((r) => fake.listen(0, "127.0.0.1", r));

function client(port) {
  const child = spawn(process.execPath, [new URL("../mcp/server.mjs", import.meta.url).pathname.replace(/^\/(\w:)/, "$1")],
    { env: { ...process.env, RENOISE_PORT: String(port) }, stdio: ["pipe", "pipe", "inherit"] });
  const waiting = new Map();
  readline.createInterface({ input: child.stdout }).on("line", (l) => { const m = JSON.parse(l); waiting.get(m.id)?.(m); });
  let id = 0;
  return { child, call: (method, params) => new Promise((r) => {
    waiting.set(++id, r); child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n"); }) };
}
const c = client(fake.address().port);
after(() => { c.child.kill(); fake.close(); });

test("handshake ed elenco", async () => {
  assert.equal((await c.call("initialize", { protocolVersion: "2025-06-18" })).result.serverInfo.name, "renoise");
  const { tools } = (await c.call("tools/list")).result;
  assert.ok(tools.length >= 12 && tools.every((t) => t.inputSchema.type === "object"));
});
test("inoltra e ricompone risposte lunghe", async () => {
  const r = await c.call("tools/call", { name: "renoise_set_song", arguments: { bpm: 170 } });
  assert.deepEqual(received.at(-1), { command: "set_song", args: { bpm: 170 } });
  assert.equal(r.result.content[0].text.length, 100_000);
});
test("errori", async () => {
  const r = await c.call("tools/call", { name: "renoise_sequence", arguments: {} });
  assert.ok(r.result.isError && r.result.content[0].text === "prova");
  assert.equal((await c.call("nulla")).error.code, -32601);
});
test("undo riprova finché il passo non è pronto", async () => {
  const r = await c.call("tools/call", { name: "renoise_undo", arguments: {} });
  assert.equal(JSON.parse(r.result.content[0].text).done, 1);
  assert.equal(undoCalls, 2);
});
test("connessione unica, riaperta dopo una caduta", async () => {
  assert.equal(connections, 1);
  const lost = await c.call("tools/call", { name: "renoise_transport", arguments: { action: "stop" } });
  assert.match(lost.result.content[0].text, /interrotta/);
  assert.ok(!(await c.call("tools/call", { name: "renoise_status" })).result.isError);
  assert.equal(connections, 2);
});
test("Renoise chiuso", async () => {
  const off = client(1);
  const r = await off.call("tools/call", { name: "renoise_status" });
  off.child.kill();
  assert.match(r.result.content[0].text, /non è raggiungibile/);
});
test("libreria", async () => {
  const r = JSON.parse((await c.call("tools/call", { name: "renoise_search_library",
    arguments: { query: "bass acid", kind: "instrument" } })).result.content[0].text);
  assert.ok(r.files.some((f) => f.endsWith("Acid Bass.xrni")));
});
test("esce quando Claude chiude", async () => {
  const other = client(fake.address().port);
  await other.call("tools/call", { name: "renoise_status" });
  const exited = new Promise((r) => other.child.on("exit", r));
  other.child.stdin.end();
  assert.equal(await exited, 0);
});

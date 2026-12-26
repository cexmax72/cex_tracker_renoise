// Prova dal vivo: MODIFICA il brano aperto in Renoise. Usare solo su un brano vuoto.
//   node ponte-claude/test/live.mjs --brano-vuoto
import assert from "node:assert/strict";
import net from "node:net";
import { spawn } from "node:child_process";
import readline from "node:readline";
import { fileURLToPath } from "node:url";

if (!process.argv.includes("--brano-vuoto")) {
  console.error("Modifica il brano aperto. Aggiungi --brano-vuoto per confermare.");
  process.exit(1);
}
const child = spawn(process.execPath, [fileURLToPath(new URL("../mcp/server.mjs", import.meta.url))],
  { stdio: ["pipe", "pipe", "inherit"], env: { ...process.env, RENOISE_TIMEOUT: "8000" } });
const waiting = new Map();
readline.createInterface({ input: child.stdout }).on("line", (l) => { const m = JSON.parse(l); waiting.get(m.id)(m); });
let id = 0;
async function raw(name, args = {}) {
  const reply = await new Promise((r) => { waiting.set(++id, r); child.stdin.write(JSON.stringify(
    { jsonrpc: "2.0", id, method: "tools/call", params: { name: `renoise_${name}`, arguments: args } }) + "\n"); });
  return { error: reply.result.isError, text: reply.result.content[0].text };
}
async function ok(name, args) {
  const { error, text } = await raw(name, args);
  assert.ok(!error, `${name} ${JSON.stringify(args)}: ${text}`);
  try { return JSON.parse(text); } catch { return text; }
}
async function refused(pattern, name, args) {
  const { error, text } = await raw(name, args);
  assert.ok(error, `${name} doveva fallire: ${text}`);
  assert.match(text, pattern);
}
const step = (what) => console.log("ok -", what);

try {
  const start = await ok("status");
  assert.equal(start.sequence.length, 1);
  assert.equal(start.instruments.length, 0, "il brano non è vuoto");
  step("status");

  const song = await ok("set_song", { bpm: 170, lpb: 4, name: "Prova è ok" });
  assert.equal(song.bpm, 170);
  assert.equal((await ok("status")).name, "Prova è ok");
  await refused(/bpm/, "set_song", { bpm: 5 });
  step("set_song");

  const find = async (query, kind) => (await ok("search_library", { query, kind })).files[0];
  const bass = await ok("load", { path: await find("acid bass", "instrument") });
  assert.equal(bass.instrument, 0);
  const sampleFile = await find("", "sample");
  const kit = await ok("load", { path: sampleFile, map_note: "C-4" });
  assert.deepEqual([kit.instrument, kit.samples], [1, 1]);
  const kit2 = await ok("load", { path: sampleFile, instrument: 1, add_to_instrument: true, map_note: "D-4" });
  assert.equal(kit2.samples, 2);
  await refused(/occupato/, "load", { path: sampleFile, instrument: 0 });
  await refused(/non trovato/, "load", { path: "X:\\assente.wav" });
  step("load");

  await ok("write_pattern", { track: 1, instrument: 1, repeat_every: 16, notes: [
    { line: 0, note: "C-4", volume: 128 }, { line: 4, note: "D-4", volume: 100, delay: 32, fx: "0R04" },
    { line: 8, note: "Bb3", column: 2, panning: 20 }, { line: 12, note: "OFF" }],
    effects: [{ line: 0, fx: "ZT8C" }] });
  let text = await ok("read_pattern", { tracks: [1], from_line: 0, to_line: 20 });
  assert.match(text, /0\| C-4 01 80 \.\. fx 1:ZT8C/);
  assert.match(text, /4\| D-4 01 64 \.\. d20 0R04/);
  assert.match(text, /8\| \. \/ A#3 01 \.\. 14/);
  assert.match(text, /12\| OFF/);
  assert.match(text, /20\| D-4/);
  step("write_pattern e read_pattern");

  // un errore nell'ultima nota non deve lasciare scritte le prime
  await refused(/nota non valida/, "write_pattern", { track: 2, notes: [{ line: 0, note: "C-4" }, { line: 1, note: "H-4" }] });
  await refused(/line/, "write_pattern", { track: 2, notes: [{ line: 99, note: "C-4" }] });
  assert.match(await ok("read_pattern", { tracks: [2] }), /vuoto/);
  step("errori senza modifiche parziali");

  await ok("write_pattern", { track: 1, clear: true, clear_from: 16 });
  text = await ok("read_pattern", { tracks: [1] });
  assert.ok(/12\| OFF/.test(text) && !/16\|/.test(text));
  await ok("undo");
  assert.match(await ok("read_pattern", { tracks: [1] }), /16\| C-4/);
  await ok("undo", { redo: true });
  assert.doesNotMatch(await ok("read_pattern", { tracks: [1] }), /16\| C-4/);
  for (let i = 0; i < 15; i += 1) {
    await ok("write_pattern", { track: 4, notes: [{ line: i, note: "C-4" }] });
    assert.equal((await ok("undo")).done, 1);
    assert.match(await ok("read_pattern", { tracks: [4] }), /vuoto/, `undo immediato, giro ${i}`);
  }
  step("clear e undo/redo");

  const g = { track: 2, instrument: 0, melody: "Attrattore di Hénon", scale: "Frigia", octave: 2, seed: 7, fx: "Misto" };
  assert.ok((await ok("generate", g)).notes_written > 10);
  const first = await ok("read_pattern", { tracks: [2] });
  await ok("generate", g);
  assert.equal(await ok("read_pattern", { tracks: [2] }), first);
  step("generate");

  assert.deepEqual(await ok("sequence", { action: "duplicate", sequence: 0 }), { sequence: 1, pattern: 1, lines: 64 });
  assert.equal((await ok("sequence", { action: "add", lines: 32, name: "Break" })).sequence, 2);
  assert.match(await ok("read_pattern", { sequence: 1 }), /C-4 01 80/);
  assert.equal((await ok("sequence", { action: "delete", sequence: 2 })).length, 2);
  step("sequence");

  const track = await ok("track", { action: "add", name: "Pad", color: "#3366ff", volume_db: -6, panning: -0.5 });
  assert.equal(track.name, "Pad");
  assert.ok(Math.abs(track.volume_db + 6) < 0.1);
  await ok("track", { action: "edit", track: track.track, mute: true });
  assert.ok((await ok("status")).tracks[track.track - 1].muted);
  const master = (await ok("status")).tracks.find((t) => t.type === "master").track;
  await refused(/Master/, "track", { action: "edit", track: master, mute: true });
  await refused(/non contiene note/, "write_pattern", { track: master, notes: [{ line: 0, note: "C-4" }] });
  await ok("track", { action: "delete", track: track.track });
  step("track");

  assert.ok((await ok("device", { action: "list_available", track: 1, query: "native" })).total > 10);
  const filter = await ok("device", { action: "add", track: 1, name: "Reverb" });
  assert.equal(filter.device, 2);
  const p = filter.parameters.find((x) => x.max > x.min);
  const changed = await ok("device", { action: "edit", track: 1, device: 2, active: false,
    parameters: [{ parameter: p.name, value: (p.min + p.max) / 2 }] });
  assert.equal(changed.active, false);
  await refused(/numero tra/, "device", { action: "edit", track: 1, device: 2, parameters: [{ parameter: p.name, value: p.max + 1 }] });
  await ok("device", { action: "delete", track: 1, device: 2 });
  step("device");

  await ok("transport", { action: "loop_pattern", sequence: 0 });
  await new Promise((r) => setTimeout(r, 1500));
  const playing = await ok("status");
  assert.ok(playing.playing && playing.loop_pattern && playing.playback);
  await ok("transport", { action: "stop" });
  // il motore audio si ferma in modo asincrono
  const limit = Date.now() + 1000;
  while ((await ok("status")).playing) assert.ok(Date.now() < limit, "stop non applicato");
  step("transport");

  // una richiesta HTTP (come da una pagina web) viene ignorata, e il ponte resta vivo
  const http = await new Promise((resolve) => {
    let got = "";
    const socket = net.connect(47855, "127.0.0.1", () => {
      socket.write('POST / HTTP/1.1\r\n\r\n');
      setTimeout(() => socket.write('{"command":"set_song","args":{"bpm":99}}\n'), 200);
      setTimeout(() => { socket.destroy(); resolve(got); }, 700);
    });
    socket.on("data", (d) => (got += d));
  });
  assert.equal(http, "");
  assert.notEqual((await ok("status")).bpm, 99);
  const large = await raw("write_pattern", { track: 3, notes: Array.from({ length: 5000 }, (_, i) => ({ line: i % 64, note: 48, column: 1 + (i % 12) })) });
  assert.ok(!large.error, large.text);
  step("protocollo");
  console.log("Tutto superato");
} catch (error) {
  console.error("FALLITO:", error.message);
  process.exitCode = 1;
} finally {
  child.kill();
}

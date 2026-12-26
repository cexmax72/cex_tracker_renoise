// Esegue ogni processo con i veri programmi CDP ai valori minimi, predefiniti e
// massimi, su sorgenti mono/stereo e 16/24/32 bit, e controlla i risultati.
//   node cdp-renoise/test/run_cdp.mjs CARTELLA_CDP [filtro]
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn, execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const cdp = process.argv[2];
const filter = process.argv[3] ?? "";
const here = path.dirname(fileURLToPath(import.meta.url));
const lua = process.env.LUA ?? "C:/Program Files/Renoise 3.5.5/Resources/3rdParty/LuaLS/bin/lua-language-server-win_x64.exe";
const root = fs.mkdtempSync(path.join(os.tmpdir(), "cdp prova "));
const slash = (p) => p.replaceAll("\\", "/");

function wav(channels, rate, bits, seconds, float) {
  const frames = Math.floor(rate * seconds), bytes = bits / 8;
  const data = Buffer.alloc(frames * channels * bytes);
  for (let i = 0; i < frames; i++) for (let c = 0; c < channels; c++) {
    const t = i / rate, env = Math.exp(-3 * t);
    const v = 0.6 * env * (Math.sin(2 * Math.PI * (110 + 40 * c) * t) + 0.4 * Math.sin(2 * Math.PI * 737 * t) + 0.2 * (Math.random() - 0.5)) / 1.5;
    const at = (i * channels + c) * bytes;
    if (float) data.writeFloatLE(v, at); else data.writeIntLE(Math.round(v * (2 ** (bits - 1) - 1)), at, bytes);
  }
  const h = Buffer.alloc(44);
  h.write("RIFF", 0); h.writeUInt32LE(36 + data.length, 4); h.write("WAVEfmt ", 8); h.writeUInt32LE(16, 16);
  h.writeUInt16LE(float ? 3 : 1, 20); h.writeUInt16LE(channels, 22); h.writeUInt32LE(rate, 24);
  h.writeUInt32LE(rate * channels * bytes, 28); h.writeUInt16LE(channels * bytes, 32); h.writeUInt16LE(bits, 34);
  h.write("data", 36); h.writeUInt32LE(data.length, 40);
  return Buffer.concat([h, data]);
}
function inspect(file) {
  const b = fs.readFileSync(file);
  let at = 12, fmt, data;
  while (at + 8 <= b.length) {
    const id = b.toString("latin1", at, at + 4), size = b.readUInt32LE(at + 4);
    if (id === "fmt ") fmt = at + 8;
    if (id === "data") { data = [at + 8, Math.min(size, b.length - at - 8)]; break; }
    at += 8 + size + (size & 1);
  }
  let tag = b.readUInt16LE(fmt);
  if (tag === 0xfffe) tag = b.readUInt16LE(fmt + 24);
  const channels = b.readUInt16LE(fmt + 2), rate = b.readUInt32LE(fmt + 4), bytes = b.readUInt16LE(fmt + 14) / 8;
  let peak = 0;
  const n = Math.floor(data[1] / bytes);
  for (let i = 0; i < n; i++) {
    const v = tag === 3 ? b.readFloatLE(data[0] + i * 4) : b.readIntLE(data[0] + i * bytes, bytes) / 2 ** (bytes * 8 - 1);
    if (!Number.isFinite(v)) return { bad: "NaN" };
    peak = Math.max(peak, Math.abs(v));
  }
  return { channels, rate, seconds: n / channels / rate, peak };
}

const sources = { mono16: wav(1, 44100, 16, 0.5), stereo24: wav(2, 48000, 24, 1.2), stereo32f: wav(2, 44100, 32, 0.12, true) };
execFileSync(lua, ["-e", `package.path='${slash(here)}/../src/?.lua;'..package.path; JOB_ROOT='${slash(root)}'; CDP_FOLDER=[[${cdp}]]; local ok,e=xpcall(dofile,debug.traceback,'${slash(here)}/make_jobs.lua'); if not ok then print(e) os.exit(1) end os.exit(0)`], { stdio: ["ignore", "inherit", "inherit"] });
const jobs = fs.readFileSync(path.join(root, "jobs.txt"), "utf8").trim().split("\n").map((l) => l.split("\t")).filter((j) => j[0].includes(filter) || j[3].includes(filter));

let failures = 0, tooShort = 0;
async function one([name, source, expected, title]) {
  const dir = path.join(root, name);
  fs.mkdirSync(dir);
  fs.renameSync(path.join(root, name + ".cmd"), path.join(dir, "job.cmd"));
  fs.writeFileSync(path.join(dir, "in.wav"), sources[source]);
  const t = Date.now();
  await new Promise((r) => {
    const child = spawn("cmd.exe", ["/d", "/c", ".\\job.cmd"], { cwd: dir, stdio: "ignore", windowsHide: true });
    const timer = setTimeout(() => execFileSync("taskkill", ["/T", "/F", "/PID", String(child.pid)], { stdio: "ignore" }), 30000);
    child.on("exit", () => { clearTimeout(timer); r(); });
  });
  let problem;
  const done = path.join(dir, "done.txt");
  const state = fs.existsSync(done) ? fs.readFileSync(done, "utf8").trim() : "timeout";
  const log = () => !fs.existsSync(path.join(dir, "log.txt")) ? "nessun log" : fs.readFileSync(path.join(dir, "log.txt"), "latin1").trim().split(/\r?\n/).slice(-4).join(" | ");
  // su 0,12 secondi alcuni processi estremi non hanno materiale: errore legittimo
  if (state !== "ok" && source === "stereo32f" && /too short|contains no data/.test(log())) tooShort++;
  else if (state !== "ok") problem = `${state}: ${log()}`;
  else {
    const r = inspect(path.join(dir, "result.wav"));
    if (r.bad) problem = r.bad;
    else if (r.channels !== (source === "mono16" ? 1 : 2)) problem = `canali ${r.channels}`;
    else if (r.rate !== (source === "stereo24" ? 48000 : 44100)) problem = `rate ${r.rate}`;
    else if (r.seconds < 0.001 || r.seconds > expected * 2 + 1) problem = `durata ${r.seconds.toFixed(3)}, attesa circa ${Number(expected).toFixed(2)}`;
    else if (r.peak < 0.5 || r.peak > 1) problem = `picco ${r.peak.toFixed(3)}`;
  }
  if (problem && ++failures <= 40) { console.log(`FALLITO ${name} (${title}, ${Date.now() - t} ms): ${problem}`); }
}
const queue = [...jobs];
await Promise.all(Array.from({ length: Math.min(8, os.cpus().length) }, async () => { while (queue.length) await one(queue.shift()); }));
console.log(`CDP: ${jobs.length - failures} su ${jobs.length} combinazioni superate (${tooShort} rifiutate perché il suono è troppo corto)`);
fs.rmSync(root, { recursive: true, force: true });
process.exitCode = failures ? 1 : 0;

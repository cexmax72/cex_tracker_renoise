#!/usr/bin/env node
// Server MCP (stdio) per Renoise. Nessuna dipendenza: parla JSON-RPC con Claude
// e una riga JSON per richiesta con il tool "Ponte Claude" dentro Renoise.
import net from "node:net";
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import readline from "node:readline";

const HOST = "127.0.0.1";
const PORT = Number(process.env.RENOISE_PORT) || 47855;
const TIMEOUT = Number(process.env.RENOISE_TIMEOUT) || 60_000;

// ---------------------------------------------------------------- Renoise

// Una sola connessione, riaperta quando serve. Le richieste arrivano qui già in fila.
let connection = null;

function connect() {
  return new Promise((resolve, reject) => {
    const socket = net.connect(PORT, HOST);
    socket.once("connect", () => {
      socket.on("close", () => { if (connection === socket) connection = null; });
      resolve(connection = socket);
    });
    socket.on("error", (error) => reject(new Error(error.code === "ECONNREFUSED"
      ? "Renoise non è raggiungibile: aprilo e controlla che Tools > Ponte Claude attivo sia spuntato."
      : `Connessione a Renoise fallita: ${error.message}`)));
  });
}

async function renoise(command, args) {
  const socket = connection ?? await connect();
  return new Promise((resolve, reject) => {
    const chunks = [];
    const finish = (error, value) => {
      clearTimeout(timer);
      socket.off("data", onData).off("close", onClose);
      error ? reject(error) : resolve(value);
    };
    const onClose = () => finish(new Error("Connessione a Renoise interrotta. Controlla lo " +
      "stato del brano: l'operazione potrebbe essere stata eseguita."));
    const onData = (chunk) => {
      chunks.push(chunk);
      if (chunk.at(-1) !== 10) return;
      let reply;
      try { reply = JSON.parse(Buffer.concat(chunks).toString("utf8")); }
      catch { return finish(new Error("Risposta di Renoise non valida")); }
      reply.ok ? finish(null, reply.result) : finish(new Error(reply.error));
    };
    const timer = setTimeout(() => {
      finish(new Error("Renoise non risponde. Forse ha una finestra di dialogo aperta. " +
        "L'operazione potrebbe comunque essere eseguita più tardi: controlla lo stato prima di ripeterla."));
      socket.destroy(); // una risposta in ritardo non deve finire alla richiesta dopo
    }, TIMEOUT);
    socket.on("data", onData).on("close", onClose);
    socket.write(JSON.stringify({ command, args }) + "\n");
  });
}

// Subito dopo una modifica Renoise non ha ancora chiuso il passo di annullamento e
// dice che non c'è niente da annullare: si riprova per un secondo.
async function undo({ times = 1, redo = false }) {
  let done = 0;
  for (let attempt = 0; attempt < 10 && done < times; attempt += 1) {
    if (attempt) await new Promise((r) => setTimeout(r, 100));
    done += (await renoise("undo", { times: times - done, redo })).done;
  }
  return { done, action: redo ? "redo" : "undo" };
}

// ---------------------------------------------------------------- Libreria

const KINDS = {
  instrument: [".xrni"],
  sample: [".wav", ".aif", ".aiff", ".flac", ".ogg", ".mp3"],
  effect_chain: [".xrnt"],
};

function libraryFolders() {
  const folders = (process.env.RENOISE_LIBRARY || "").split(path.delimiter).filter(Boolean);
  const programs = process.env.ProgramFiles || "C:\\Program Files";
  try {
    const versions = fs.readdirSync(programs).filter((n) => /^Renoise/.test(n))
      .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
    if (versions.length) folders.push(path.join(programs, versions.at(-1), "Resources", "Library"));
  } catch { /* cartella assente: restano le altre */ }
  folders.push(path.join(os.homedir(), "Documents", "Renoise"));
  return folders.filter((folder) => fs.existsSync(folder));
}

function searchLibrary({ query = "", kind, limit = 40 }) {
  const words = query.toLowerCase().split(/\s+/).filter(Boolean);
  const extensions = kind ? KINDS[kind] : Object.values(KINDS).flat();
  if (!extensions) throw new Error(`kind sconosciuto: ${kind}`);
  const found = [];
  let total = 0;
  for (const root of libraryFolders()) {
    for (const entry of fs.readdirSync(root, { recursive: true })) {
      const name = entry.toLowerCase();
      if (!extensions.includes(path.extname(name)) || !words.every((w) => name.includes(w))) continue;
      total += 1;
      if (found.length < limit) found.push(path.join(root, entry));
    }
  }
  return { total, files: found, folders: libraryFolders() };
}

// ---------------------------------------------------------------- Strumenti MCP

const int = (description, minimum, maximum) => ({ type: "integer", description, minimum, maximum });
const num = (description, minimum, maximum) => ({ type: "number", description, minimum, maximum });
const str = (description, values) => ({ type: "string", description, ...(values && { enum: values }) });
const bool = (description) => ({ type: "boolean", description });
const TRACK = int("Traccia, da 1. Predefinita: quella selezionata", 1);
const SEQUENCE = int("Posizione nella sequenza, da 0", 0);
const PATTERN = int("Numero del pattern, da 0. Predefinito: quello selezionato", 0);
const NOTE = { type: ["string", "integer"], description: "C-4, F#3, Bb2, OFF, oppure 0-119 (C-4 = 48)" };

function tool(name, description, properties, { required = [], readOnly = false, run } = {}) {
  return {
    definition: {
      name: `renoise_${name}`, description,
      inputSchema: { type: "object", properties, required, additionalProperties: false },
      annotations: { readOnlyHint: readOnly, openWorldHint: false },
    },
    run: run ?? ((args) => renoise(name, args)),
  };
}

const tools = [
  tool("status", "Panoramica del brano aperto in Renoise: tempo, sequenza, tracce, strumenti, " +
    "selezione. Da chiamare per prima. Numerazione come in Renoise: linee, sequenza, pattern e " +
    "strumenti da 0; tracce, colonne e dispositivi da 1. Gli strumenti qui sono decimali.",
    {}, { readOnly: true }),
  tool("set_song", "Cambia tempo, risoluzione o nome del brano.", {
    bpm: num("Battiti al minuto", 32, 999),
    lpb: int("Linee per battito; 4 = una linea è un sedicesimo", 1, 256),
    tpl: int("Tick per linea", 1, 16), name: str("Titolo"), artist: str("Autore"),
  }),
  tool("transport", "Avvia o ferma la riproduzione.", {
    action: str("play_song, loop_pattern (ripete un pattern) o stop",
      ["play_song", "loop_pattern", "stop"]),
    sequence: SEQUENCE,
  }, { required: ["action"] }),
  tool("read_pattern", "Legge le note e gli effetti di un pattern, solo le linee non vuote.", {
    sequence: SEQUENCE, pattern: PATTERN,
    tracks: { type: "array", items: { type: "integer", minimum: 1 }, description: "Predefinito: tutte" },
    from_line: int("Prima linea", 0), to_line: int("Ultima linea, compresa", 0),
  }, { readOnly: true }),
  tool("write_pattern", "Scrive note ed effetti in una traccia. Le celle non indicate restano come " +
    "sono, a meno di clear. Accordi: una nota per colonna. Con repeat_every si scrive una battuta e " +
    "la si ripete fino a fine pattern. Una nota suona fino alla successiva nella stessa colonna o a " +
    "OFF. Per svuotare: clear senza note.", {
    sequence: SEQUENCE, pattern: PATTERN, track: TRACK,
    instrument: int("Strumento usato dalle note che non ne indicano uno", 0, 254),
    notes: { type: "array", items: { type: "object", required: ["line"], additionalProperties: false,
      properties: {
        line: int("Linea, da 0", 0, 511), note: NOTE,
        column: int("Colonna nota, predefinita 1", 1, 12),
        instrument: int("Strumento", 0, 254), volume: int("Volume, 128 = pieno", 0, 128),
        panning: int("0 sinistra, 64 centro, 128 destra", 0, 128),
        delay: int("Ritardo in 1/256 di linea", 0, 255),
        fx: str("Effetto sul campione: 0R04 retrig ogni 4 tick, 0S80 offset, 0B00 reverse, " +
          "0U10/0D10 pitch, 0G20 glide, 0Y80 suona a volte"),
      } } },
    effects: { type: "array", description: "Colonne effetti della traccia",
      items: { type: "object", required: ["line", "fx"], additionalProperties: false, properties: {
        line: int("Linea, da 0", 0, 511), fx: str("4 caratteri, es. ZT8C (tempo), 0L80 (volume)"),
        column: int("Colonna effetti, predefinita 1", 1, 8) } } },
    repeat_every: int("Ripete note ed effetti ogni N linee", 1, 512),
    clear: bool("Prima svuota la traccia, tutte le colonne"),
    clear_from: int("Con clear: prima linea", 0), clear_to: int("Con clear: ultima linea", 0),
  }),
  tool("generate", "Genera un pattern algoritmico in una colonna di note, sostituendone il " +
    "contenuto: ritmo euclideo più melodia casuale o caotica. Stesso seme, stesso risultato.", {
    sequence: SEQUENCE, pattern: PATTERN, track: TRACK,
    column: int("Colonna nota, predefinita 1", 1, 12), instrument: int("Strumento", 0, 254),
    from_line: int("Prima linea", 0), to_line: int("Ultima linea", 0),
    steps: int("Passi del ciclo ritmico (16)", 1, 64), pulses: int("Colpi nel ciclo (7)", 0, 64),
    rotation: int("Rotazione del ritmo", 0, 63), step_lines: int("Linee per passo (1)", 1, 16),
    probability: num("Quanti colpi sopravvivono (1)", 0, 1),
    ghosts: num("Note piano nei passi vuoti (0)", 0, 1),
    loop: int("Ripete le scelte casuali ogni N passi, 0 = mai (16)", 0, 512),
    melody: str("Sorgente", ["Nota fissa", "Casuale", "Passeggiata", "Mappa logistica",
      "Attrattore di Hénon"]),
    chaos: num("Da ripetitivo a imprevedibile (0.4)", 0, 1),
    scale: str("Scala", ["Cromatica", "Maggiore", "Minore naturale", "Minore armonica", "Dorica",
      "Frigia", "Lidia", "Misolidia", "Pentatonica min.", "Pentatonica magg.", "Blues",
      "Toni interi", "Hirajoshi"]),
    root: int("Tonica, 0 = C", 0, 11), octave: int("Ottava (4)", 0, 9),
    range: int("Gradi della scala disponibili (8)", 1, 28),
    volume: int("Volume (96)", 1, 127), accent: int("Accento sul battito (24)", 0, 127),
    volume_random: num("Variazione del volume (0.2)", 0, 1), swing: num("1 = terzina (0)", 0, 1),
    humanize: num("Ritardi casuali (0)", 0, 1),
    length: int("Linee prima del note-off, 0 = nessuno", 0, 64),
    fx: str("Effetti", ["Nessuno", "Retrig (0R)", "Reverse (0B)", "Offset (0S)", "Misto"]),
    fx_amount: num("Probabilità degli effetti (0.15)", 0, 1), seed: int("Seme (1)", 1, 9999),
  }),
  tool("sequence", "Gestisce la sequenza dei pattern: add aggiunge un pattern vuoto (in fondo, o " +
    "dopo 'sequence'), duplicate copia quello indicato subito dopo, delete toglie la posizione, " +
    "edit cambia lunghezza o nome, select lo mostra.", {
    action: str("Azione", ["add", "duplicate", "delete", "edit", "select"]), sequence: SEQUENCE,
    lines: int("Lunghezza del pattern", 1, 512), name: str("Nome del pattern"),
  }, { required: ["action"] }),
  tool("track", "Aggiunge, modifica o elimina una traccia (con tutto il suo contenuto).", {
    action: str("Azione", ["add", "edit", "delete"]), track: TRACK, name: str("Nome"),
    color: str("Colore, es. #ff8800"), volume_db: num("Volume in dB; -200 = silenzio", -200, 3),
    panning: num("-1 sinistra, 1 destra", -1, 1), mute: bool("Silenzia"), solo: bool("Solo"),
  }, { required: ["action"] }),
  tool("device", "Effetti di una traccia: list_available cerca quelli installati, add ne inserisce " +
    "uno, read legge i parametri, edit li cambia, delete lo toglie. Il dispositivo 1 è il mixer, " +
    "gli effetti partono da 2.", {
    action: str("Azione", ["list_available", "add", "read", "edit", "delete"]), track: TRACK,
    query: str("Per list_available, es. 'native' o 'reverb'"),
    name: str("Per add: nome o path dell'effetto"), device: int("Posizione nella catena", 1),
    active: bool("Per edit: acceso o in bypass"),
    parameters: { type: "array", items: { type: "object", required: ["parameter", "value"],
      additionalProperties: false, properties: {
        parameter: { type: ["string", "integer"], description: "Nome o indice" },
        value: { type: "number", description: "Tra min e max del parametro" } } } },
  }, { required: ["action"] }),
  tool("search_library", "Cerca strumenti, campioni e catene di effetti nelle cartelle di Renoise " +
    "su disco. Funziona anche con Renoise chiuso.", {
    query: str("Parole nel nome o nella cartella, es. 'kick' o 'instruments bass'"),
    kind: str("Tipo", Object.keys(KINDS)), limit: int("Massimo risultati (40)", 1, 500),
  }, { readOnly: true, run: async (args) => searchLibrary(args) }),
  tool("load", "Carica un file nel brano: .xrni o campione audio in uno slot strumento (il primo " +
    "libero, se non indicato), .xrnt come effetti di una traccia. Per un kit: carica il primo " +
    "campione con map_note, poi gli altri con add_to_instrument e map_note.", {
    path: str("Percorso completo del file"), instrument: int("Slot strumento", 0, 254),
    replace: bool("Sovrascrive uno slot occupato"),
    add_to_instrument: bool("Aggiunge il campione allo strumento invece di crearne uno"),
    map_note: { ...NOTE, description: "Assegna il campione a questa sola nota, es. C-4" },
    track: int("Per .xrnt: traccia", 1),
  }, { required: ["path"] }),
  tool("undo", "Annulla (o ripete) le ultime modifiche al brano, anche quelle fatte a mano " +
    "dall'utente.", {
    times: int("Quante (1)", 1, 50), redo: bool("Ripete invece di annullare"),
  }, { run: undo }),
];
const byName = new Map(tools.map((t) => [t.definition.name, t]));

// ---------------------------------------------------------------- JSON-RPC

async function handle(method, params = {}) {
  switch (method) {
    case "initialize":
      return {
        protocolVersion: params.protocolVersion ?? "2025-06-18",
        capabilities: { tools: {} },
        serverInfo: { name: "renoise", version: "1.0.0" },
        instructions: "Controlla il brano aperto in Renoise. Inizia da renoise_status. Ogni " +
          "modifica si annulla con renoise_undo o Ctrl+Z.",
      };
    case "ping": return {};
    case "tools/list": return { tools: tools.map((t) => t.definition) };
    case "tools/call": {
      const target = byName.get(params.name);
      if (!target) throw Object.assign(new Error(`Strumento sconosciuto: ${params.name}`), { code: -32602 });
      try {
        const result = await target.run(params.arguments ?? {});
        const text = typeof result === "string" ? result : JSON.stringify(result);
        return { content: [{ type: "text", text }] };
      } catch (error) {
        return { content: [{ type: "text", text: error.message }], isError: true };
      }
    }
    default: throw Object.assign(new Error(`Metodo sconosciuto: ${method}`), { code: -32601 });
  }
}

const send = (message) => process.stdout.write(JSON.stringify({ jsonrpc: "2.0", ...message }) + "\n");

// Una richiesta alla volta: le modifiche arrivano a Renoise nell'ordine giusto.
let queue = Promise.resolve();
const input = readline.createInterface({ input: process.stdin });
input.on("line", (line) => {
  if (!line.trim()) return;
  let message;
  try { message = JSON.parse(line); }
  catch { return send({ id: null, error: { code: -32700, message: "JSON non valido" } }); }
  if (message.id === undefined || !message.method) return; // notifiche
  queue = queue.then(async () => {
    try { send({ id: message.id, result: await handle(message.method, message.params) }); }
    catch (error) { send({ id: message.id, error: { code: error.code ?? -32603, message: error.message } }); }
  });
});
// Claude ha chiuso: finita la coda si esce, altrimenti la connessione terrebbe vivo il processo
input.on("close", () => queue.then(() => process.exit(0)));

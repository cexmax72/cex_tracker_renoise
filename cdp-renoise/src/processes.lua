-- Catalogo dei processi CDP e costruzione dei comandi. Lua puro, senza Renoise.
--
-- Ogni processo lavora su un file mono "in" e scrive "out". 'spectral' indica che
-- i file sono analisi .ana: l'analisi e la risintesi si aggiungono da sole.
-- build(p, info) restituisce una o piu' righe {programma, argomenti...};
-- info = { frames =, rate =, duration = } del campione di partenza.

local processes = {}

local floor, min, max = math.floor, math.min, math.max

local FFT, OVERLAP = 1024, 3
local HOP = FFT / 2 ^ OVERLAP

processes.MAX_OUTPUT_SECONDS = 180

local function windows(info) return max(2, floor(info.frames / HOP) - 1) end

local function real(name, label, lo, hi, default, unit)
  return { name = name, label = label, min = lo, max = hi, default = default, unit = unit or "" }
end
local function whole(name, label, lo, hi, default, unit)
  local p = real(name, label, lo, hi, default, unit)
  p.integer = true
  return p
end

processes.list = {
  -------------------------------------------------------------------- Spettro
  { name = "Spettro: sfocatura", spectral = true,
    about = "Media lo spettro nel tempo: gli attacchi si sciolgono in una nuvola.",
    params = { whole("amount", "Finestre", 2, 400, 40) },
    build = function(p, info)
      return { { "blur", "blur", "in", "out", min(p.amount, windows(info)) } }
    end },
  { name = "Spettro: allungamento", spectral = true,
    about = "Cambia la durata senza cambiare l'altezza.",
    params = { real("ratio", "Durata", 0.1, 20, 4, "x") },
    length = function(p) return p.ratio end,
    build = function(p) return { { "stretch", "time", "1", "in", "out", p.ratio } } end },
  { name = "Spettro: drone", spectral = true,
    about = "Allunga e poi sfoca: da un suono breve a un tappeto fermo.",
    params = { real("ratio", "Durata", 2, 30, 12, "x"),
      whole("amount", "Sfocatura", 2, 400, 150) },
    length = function(p) return p.ratio end,
    build = function(p, info)
      return { { "stretch", "time", "1", "in", "tmp", p.ratio },
        { "blur", "blur", "tmp", "out", min(p.amount, floor(windows(info) * p.ratio * 0.9)) } }
    end },
  { name = "Spettro: solo le parziali forti", spectral = true,
    about = "Tiene le N componenti più forti: poche = scheletro sinusoidale.",
    params = { whole("keep", "Parziali", 1, 200, 12) },
    build = function(p) return { { "hilite", "trace", "1", "in", "out", p.keep } } end },
  { name = "Spettro: spostamento in Hz", spectral = true,
    about = "Sposta tutto della stessa quantità in Hz: rende inarmonico, metallico.",
    params = { real("shift", "Spostamento", -2000, 2000, 150, " Hz") },
    build = function(p) return { { "strange", "shift", "1", "in", "out", p.shift } } end },
  { name = "Spettro: coro caotico", spectral = true,
    about = "Sparpaglia ampiezza e frequenza di ogni parziale.",
    params = { real("amp", "Ampiezze", 1, 100, 4), real("freq", "Frequenze", 1, 4, 1.1) },
    build = function(p) return { { "blur", "chorus", "5", "in", "out", p.amp, p.freq } } end },
  { name = "Spettro: diradamento", spectral = true,
    about = "Tiene bande scelte a caso in ogni istante: acquoso, sbriciolato.",
    params = { whole("keep", "Bande tenute", 5, 200, 30) },
    build = function(p) return { { "blur", "scatter", "in", "out", p.keep } } end },
  { name = "Spettro: passeggiata ubriaca", spectral = true,
    about = "Rilegge il suono avanti e indietro a passi casuali.",
    params = { whole("range", "Passo", 1, 200, 12, " finestre"),
      real("ratio", "Durata", 0.5, 10, 2, "x") },
    length = function(p) return p.ratio end,
    build = function(p, info)
      return { { "blur", "drunk", "in", "out", 
        -- oltre un ottavo del suono CDP a volte fallisce ("step too large")
        max(1, min(p.range, floor(windows(info) / 8))), 0,
        info.duration * p.ratio } }
    end },
  { name = "Spettro: apertura", spectral = true,
    about = "Allontana le armoniche tra loro sopra una frequenza: campane e metalli.",
    params = { real("ratio", "Apertura", 0.5, 4, 1.5, "x"),
      real("from", "Da", 20, 5000, 200, " Hz"), real("curve", "Curva", 0.2, 4, 1) },
    build = function(p)
      return { { "stretch", "spectrum", "1", "in", "out", p.from, p.ratio, p.curve } }
    end },
  { name = "Spettro: ondeggiamento inarmonico", spectral = true,
    about = "Oscilla fra lo stato armonico e quello inarmonico.",
    params = { real("rate", "Velocità", 0.1, 20, 2, " Hz"),
      real("ratio", "Apertura", 1, 4, 1.4, "x"), real("from", "Da", 20, 5000, 200, " Hz") },
    build = function(p, info)
      -- almeno un'oscillazione intera nel suono
      local slowest = info.rate / HOP / windows(info)
      return { { "strange", "waver", "1", "in", "out", max(p.rate, slowest), p.ratio, p.from } }
    end },

  -------------------------------------------------------------------- Waveset
  { name = "Waveset: ripetizione",
    about = "Ripete ogni gruppo di cicli d'onda: allunga e ronza.",
    params = { whole("times", "Ripetizioni", 2, 32, 4), whole("group", "Cicli per gruppo", 1, 64, 1) },
    length = function(p) return p.times end,
    build = function(p)
      return { { "distort", "repeat", "in", "out", p.times, "-c" .. p.group } }
    end },
  { name = "Waveset: interpolazione",
    about = "Allunga trasformando ogni ciclo nel successivo: liquido, vocale.",
    params = { whole("times", "Moltiplicatore", 2, 32, 6) },
    length = function(p) return p.times end,
    build = function(p) return { { "distort", "interpolate", "in", "out", p.times } } end },
  { name = "Waveset: inversione",
    about = "Rovescia gruppi di cicli lasciandoli al loro posto.",
    params = { whole("group", "Cicli per gruppo", 1, 200, 8) },
    build = function(p) return { { "distort", "reverse", "in", "out", p.group } } end },
  { name = "Waveset: omissione",
    about = "Toglie A cicli ogni B: gate irregolare legato all'altezza.",
    params = { whole("omit", "Togli", 1, 31, 1), whole("every", "Ogni", 2, 32, 3) },
    build = function(p)
      return { { "distort", "omit", "in", "out", min(p.omit, p.every - 1), p.every } }
    end },
  { name = "Waveset: moltiplicazione",
    about = "Moltiplica la frequenza di ogni ciclo: distorsione brillante.",
    params = { whole("times", "Moltiplicatore", 2, 16, 3) },
    build = function(p) return { { "distort", "multiply", "in", "out", p.times } } end },
  { name = "Waveset: media",
    about = "Media la forma di gruppi di cicli: arrotonda e impasta.",
    params = { whole("group", "Cicli", 2, 100, 8) },
    build = function(p) return { { "distort", "average", "in", "out", p.group } } end },
  { name = "Waveset: frattale",
    about = "Sovrappone a ogni ciclo copie in miniatura di se stesso.",
    params = { whole("scale", "Scala", 2, 100, 6), real("level", "Livello", 0.05, 2, 0.6) },
    build = function(p)
      return { { "distort", "fractal", "in", "out", p.scale, p.level, "-p0.4" } }
    end },
  { name = "Waveset: telescopio",
    about = "Schiaccia N cicli in uno: accorcia, percussivo.",
    params = { whole("group", "Cicli", 2, 32, 4) },
    build = function(p) return { { "distort", "telescope", "in", "out", p.group } } end },

  -------------------------------------------------------------------- Tempo
  { name = "Tempo: tritatutto", linked = true,
    about = "Taglia in pezzi e li rimescola nella stessa durata, più volte.",
    params = { whole("times", "Passate", 1, 50, 3), real("chunk", "Pezzo", 0.02, 0.5, 0.06, " s") },
    build = function(p, info)
      return { { "modify", "radical", "2", "in", "out", p.times,
        min(p.chunk, info.duration / 3), "-n" } }
    end },
  { name = "Tempo: rimontaggio casuale", linked = true,
    about = "Incolla frammenti presi a caso fino alla durata scelta.",
    params = { real("low", "Pezzo minimo", 0.035, 0.5, 0.05, " s"),
      real("high", "Pezzo massimo", 0.05, 1, 0.2, " s"),
      real("ratio", "Durata", 1, 10, 2, "x"), whole("seed", "Seme", 1, 999, 1) },
    length = function(p) return p.ratio end,
    build = function(p, info)
      local high = min(max(p.high, p.low + 0.01), info.duration * 0.8)
      local low = min(p.low, high * 0.8)
      return { { "extend", "scramble", "1", "in", "out", low, high, info.duration * p.ratio,
        "-w" .. floor(min(15, low * 1000 / 3)), "-s" .. p.seed } }
    end },
  { name = "Tempo: iterazione", linked = true,
    about = "Ripete il suono con intervalli e altezze che variano.",
    params = { whole("times", "Ripetizioni", 2, 40, 8), real("delay", "Intervallo", 0.05, 1, 0.5, "x"),
      real("pitch", "Altezza casuale", 0, 12, 1, " st"), whole("seed", "Seme", 1, 999, 1) },
    length = function(p) return p.times * p.delay + 1 end,
    build = function(p, info)
      return { { "extend", "iterate", "2", "in", "out", p.times,
        ("-d%.5f"):format(info.duration * p.delay), "-r0.2", "-p" .. p.pitch, "-a0.2",
        "-s" .. p.seed } }
    end },
  { name = "Tempo: bassa risoluzione",
    about = "Riduce bit e frequenza di campionamento.",
    params = { whole("bits", "Bit", 1, 16, 6), whole("divide", "Divisione SR", 1, 64, 4) },
    build = function(p)
      return { { "modify", "radical", "4", "in", "out", p.bits, p.divide } }
    end },
  { name = "Tempo: modulazione ad anello",
    about = "Moltiplica per una sinusoide.",
    params = { real("freq", "Frequenza", 1, 5000, 220, " Hz") },
    build = function(p) return { { "modify", "radical", "5", "in", "out", p.freq } } end },
}

function processes.defaults(process)
  local p = {}
  for _, param in ipairs(process.params) do p[param.name] = param.default end
  return p
end

function processes.clean(process, values)
  local p = {}
  for _, param in ipairs(process.params) do
    local v = max(param.min, min(param.max, values[param.name] or param.default))
    p[param.name] = param.integer and floor(v + 0.5) or v
  end
  return p
end

function processes.output_seconds(process, p, info)
  return info.duration * (process.length and process.length(p) or 1)
end

---------------------------------------------------------------------------
-- File di comandi. Tutto avviene in una cartella di lavoro con in.wav; il
-- risultato e' result.wav e la fine e' segnalata da done.txt ("ok" o il
-- programma che ha fallito). CDP non segnala sempre gli errori con il codice di
-- uscita, quindi dopo ogni passo si controlla che il file esista.

local function argument(value)
  if type(value) ~= "number" then return tostring(value) end
  if value % 1 == 0 then return ("%d"):format(value) end
  return (("%.6f"):format(value):gsub("0+$", ""))
end

function processes.script(process, values, info, folder, normalize)
  local p = processes.clean(process, values)
  -- %% raddoppiato: in un file .cmd % introduce una variabile
  local lines = { "@echo off", 'cd /d "%~dp0"',
    ('set "CDP=%s"'):format((folder:gsub("%%", "%%%%"))) }

  local function step(output, program, ...)
    local words = {}
    for i, word in ipairs { ... } do words[i] = argument(word) end
    local command = ('"%%CDP%%\\%s.exe" %s'):format(program, table.concat(words, " "))
    -- redirect in testa: "-o3>>log.txt" sarebbe letto come canale 3
    lines[#lines + 1] = ">>log.txt echo " .. program .. " " .. table.concat(words, " ")
    lines[#lines + 1] = command .. " <nul >>log.txt 2>&1"
    lines[#lines + 1] = ('if not exist %s (set "BAD=%s" & goto fail)'):format(output, program)
  end

  local function channel(input, n)
    local names = { ["in"] = input, out = "out" .. n .. ".wav" }
    if process.spectral then
      names["in"], names.tmp, names.out = "a" .. n .. ".ana", "t" .. n .. ".ana", "b" .. n .. ".ana"
      step(names["in"], "pvoc", "anal", "1", input, names["in"], "-c" .. FFT, "-o" .. OVERLAP)
    end
    for _, command in ipairs(process.build(p, info)) do
      local words, output = {}, nil
      for i = 2, #command do
        words[i - 1] = names[command[i]] or command[i]
        if command[i] == "tmp" or command[i] == "out" then output = output or names[command[i]] end
      end
      -- con "tmp" come ingresso l'uscita e' "out"
      for i = 2, #command do if command[i] == "out" then output = names.out end end
      step(output, command[1], (table.unpack or unpack)(words))
    end
    if process.spectral then
      step("out" .. n .. ".wav", "pvoc", "synth", names.out, "out" .. n .. ".wav")
    end
  end

  local final
  if info.channels == 2 and not process.linked then
    step("in_c1.wav", "housekeep", "chans", "1", "in.wav", "1")
    step("in_c2.wav", "housekeep", "chans", "1", "in.wav", "2")
    channel("in_c1.wav", 1)
    channel("in_c2.wav", 2)
    step("mix.wav", "submix", "interleave", "out1.wav", "out2.wav", "mix.wav")
    final = "mix.wav"
  else
    -- 'linked': il programma accetta lo stereo, e i tagli casuali devono
    -- cadere negli stessi punti sui due canali
    channel("in.wav", 1)
    final = "out1.wav"
  end
  if normalize then
    step("loud.wav", "modify", "loudness", "4", final, "loud.wav", "-l0.95")
    final = "loud.wav"
  end
  lines[#lines + 1] = "move /y " .. final .. " result.wav >nul"
  lines[#lines + 1] = "echo ok>done.tmp"
  lines[#lines + 1] = "goto end"
  lines[#lines + 1] = ":fail"
  lines[#lines + 1] = "echo %BAD%>done.tmp"
  lines[#lines + 1] = ":end"
  lines[#lines + 1] = "ren done.tmp done.txt"
  return table.concat(lines, "\r\n") .. "\r\n"
end

return processes

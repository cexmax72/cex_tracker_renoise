-- Motore generativo: Lua puro (5.1/LuaJIT e 5.4), nessuna dipendenza da Renoise.
--
-- Ogni passo ha un "genoma" di valori 0..1, uno per aspetto (altezza, volume...),
-- ricavati dal seme. I parametri li interpretano, le mutazioni ne sostituiscono
-- alcuni: cosi' muovere un controllo non rimescola tutto il resto.

local engine = {}

local floor, min, max = math.floor, math.min, math.max

engine.NOTE_OFF = 120
engine.MAX_STEPS = 512

engine.NOTE_NAMES = {
  "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"
}

engine.SCALES = {
  { name = "Cromatica",        notes = {0,1,2,3,4,5,6,7,8,9,10,11} },
  { name = "Maggiore",         notes = {0,2,4,5,7,9,11} },
  { name = "Minore naturale",  notes = {0,2,3,5,7,8,10} },
  { name = "Minore armonica",  notes = {0,2,3,5,7,8,11} },
  { name = "Dorica",           notes = {0,2,3,5,7,9,10} },
  { name = "Frigia",           notes = {0,1,3,5,7,8,10} },
  { name = "Lidia",            notes = {0,2,4,6,7,9,11} },
  { name = "Misolidia",        notes = {0,2,4,5,7,9,10} },
  { name = "Pentatonica min.", notes = {0,3,5,7,10} },
  { name = "Pentatonica magg.",notes = {0,2,4,7,9} },
  { name = "Blues",            notes = {0,3,5,6,7,10} },
  { name = "Toni interi",      notes = {0,2,4,6,8,10} },
  { name = "Hirajoshi",        notes = {0,2,3,7,8} },
}

engine.MELODIES = {
  "Nota fissa", "Casuale", "Passeggiata", "Mappa logistica", "Attrattore di Hénon"
}
engine.FX = { "Nessuno", "Retrig (0R)", "Reverse (0B)", "Offset (0S)", "Misto" }

engine.DEFAULTS = {
  steps = 16, pulses = 7, rotation = 0, step_lines = 1,
  probability = 1, ghosts = 0, loop = 16,
  melody = 3, chaos = 0.4, scale = 9, root = 0, octave = 4, range = 8,
  volume = 96, accent = 24, volume_random = 0.2,
  swing = 0, humanize = 0, length = 0,
  fx = 1, fx_amount = 0.15,
  seed = 1,
}

local function clamp(v, lo, hi) return max(lo, min(hi, v)) end

---------------------------------------------------------------------------
-- Generatore pseudocasuale (Park-Miller): stesso seme, stesso risultato.

function engine.rng(seed, stream)
  local state = (floor(seed) * 48271 + (stream or 0) * 7919 + 12345) % 2147483646 + 1
  local function next_value()
    state = (state * 16807) % 2147483647
    return (state - 1) / 2147483646
  end
  for _ = 1, 8 do next_value() end
  return next_value
end

---------------------------------------------------------------------------
-- Ritmo euclideo: 'pulses' colpi distribuiti su 'steps' passi. Il primo passo
-- e' sempre un colpo; la rotazione positiva sposta il ritmo in avanti.

function engine.euclid(steps, pulses, rotation)
  steps = max(1, floor(steps))
  pulses = clamp(floor(pulses), 0, steps)
  local out = {}
  for i = 0, steps - 1 do
    out[(i + (rotation or 0)) % steps + 1] = (i * pulses) % steps < pulses
  end
  return out
end

---------------------------------------------------------------------------
-- Sorgenti melodiche: n valori in 0..1.

local function normalize(values)
  local lo, hi = math.huge, -math.huge
  for _, v in ipairs(values) do lo, hi = min(lo, v), max(hi, v) end
  for i, v in ipairs(values) do
    values[i] = (hi - lo) > 1e-9 and (v - lo) / (hi - lo) or 0
  end
  return values
end

local melody_sources = {
  function(n) -- nota fissa
    local out = {}
    for i = 1, n do out[i] = 0 end
    return out
  end,
  function(n, chaos, rnd) -- casuale: poco caos = torna spesso alla tonica
    local out = {}
    for i = 1, n do
      local v, tonic = rnd(), rnd()
      out[i] = tonic < (1 - chaos) * 0.7 and 0 or v
    end
    return out
  end,
  function(n, chaos, rnd) -- passeggiata con rimbalzo ai bordi
    local out, x = {}, 0
    for i = 1, n do
      out[i] = x
      x = x + (rnd() * 2 - 1) * (0.1 + 0.6 * chaos)
      if x < 0 then x = -x end
      if x > 1 then x = 2 - x end
    end
    return out
  end,
  function(n, chaos, rnd) -- logistica: periodica a sinistra, caotica a destra
    local r = 3.4 + 0.599 * chaos
    local out, x = {}, 0.1 + 0.8 * rnd()
    for _ = 1, 200 do x = r * x * (1 - x) end
    for i = 1, n do
      out[i] = x
      x = r * x * (1 - x)
    end
    return out
  end,
  function(n, chaos, rnd) -- Henon, x normalizzata sull'orbita
    local a, b = 1.0 + 0.4 * chaos, 0.3
    local out, x, y = {}, rnd() * 0.2 - 0.1, rnd() * 0.2 - 0.1
    for i = 1, 200 + n do
      x, y = 1 - a * x * x + y, b * x
      if i > 200 then out[i - 200] = x end
    end
    return normalize(out)
  end,
}

---------------------------------------------------------------------------
-- Genoma

local GENES = { "gate", "ghost", "volume", "delay", "fx", "fx_kind", "fx_value" }

-- Numero di passi distinti prima che il genoma si ripeta.
function engine.genome_length(p, lines)
  local total = clamp(math.ceil(lines / p.step_lines), 1, engine.MAX_STEPS)
  return p.loop > 0 and min(p.loop, total) or total
end

local function build_genome(p, n)
  local genome = {}
  genome.pitch = melody_sources[p.melody](n, p.chaos, engine.rng(p.seed, 1))
  for index, name in ipairs(GENES) do
    local rnd, values = engine.rng(p.seed, index + 1), {}
    for i = 1, n do values[i] = rnd() end
    genome[name] = values
  end
  return genome
end

---------------------------------------------------------------------------
-- Mutazioni: { flip = {[passo]=true}, pitch = {[passo]=v}, volume = ... }

function engine.no_mutations()
  return { flip = {}, pitch = {}, volume = {}, fx = {}, fx_kind = {}, fx_value = {} }
end

-- Restituisce una nuova tabella: l'originale resta valida per tornare indietro.
function engine.mutate(mutations, n, amount, rnd)
  local out = {}
  for name, values in pairs(mutations) do
    out[name] = {}
    for i, v in pairs(values) do out[name][i] = v end
  end
  for _ = 1, max(1, floor(amount * n + 0.5)) do
    local i, what = floor(rnd() * n) + 1, rnd()
    i = min(i, n)
    if what < 0.25 then
      out.flip[i] = (not out.flip[i]) or nil
    elseif what < 0.7 then
      out.pitch[i] = rnd()
    elseif what < 0.85 then
      out.volume[i] = rnd()
    else
      out.fx[i], out.fx_kind[i], out.fx_value[i] = rnd(), rnd(), rnd()
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Altezza

function engine.pitch(p, value)
  local notes = engine.SCALES[p.scale].notes
  local degree = min(floor(value * p.range), p.range - 1)
  local note = p.octave * 12 + p.root + notes[degree % #notes + 1]
    + 12 * floor(degree / #notes)
  while note > 119 do note = note - 12 end
  return max(0, note)
end

---------------------------------------------------------------------------
-- Effetti: restituisce numero ("0R") e quantita' (0-255)

local function effect(kind, value, tpl)
  if kind == 2 then
    -- 0Rxy: y = tick fra i colpi. Solo divisori dei tick per linea, cosi'
    -- le ripetizioni restano regolari.
    local choices = {}
    for y = 1, min(15, tpl - 1) do
      if tpl % y == 0 and tpl / y <= 6 then choices[#choices + 1] = y end
    end
    if #choices == 0 then return nil end
    return "0R", choices[min(floor(value * #choices) + 1, #choices)]
  elseif kind == 3 then
    return "0B", 0
  elseif kind == 4 then
    return "0S", (floor(value * 15) + 1) * 16
  end
end

---------------------------------------------------------------------------
-- Resa finale: { [linea] = {note, volume, delay, fx, fx_amount, ghost} }
-- lines = linee da riempire, context = { lpb =, tpl = }

function engine.render(p, lines, mutations, context)
  mutations = mutations or engine.no_mutations()
  local lpb = context and context.lpb or 4
  local tpl = context and context.tpl or 12
  local n = engine.genome_length(p, lines)
  local genome = build_genome(p, n)
  local rhythm = engine.euclid(p.steps, p.pulses, p.rotation)
  local events, order = {}, {}

  local function gene(name, i)
    local changed = mutations[name] and mutations[name][i]
    return changed or genome[name][i]
  end

  for step = 0, math.ceil(lines / p.step_lines) - 1 do
    local i = step % n + 1
    local on = rhythm[step % p.steps + 1]
    if mutations.flip[i] then on = not on end

    local hit = on and genome.gate[i] < p.probability
    local ghost = not on and genome.ghost[i] < p.ghosts

    if hit or ghost then
      -- swing 1 = terzina: il passo pari cade a 2/3 della coppia
      local offset = (step % 2 == 1) and p.swing * p.step_lines / 3 or 0
      offset = offset + gene("delay", i) * p.humanize * 0.5
      local ticks = floor(min(offset, p.step_lines - 1 / 256) * 256 + 0.5)
      local line = step * p.step_lines + floor(ticks / 256) + 1

      if line <= lines then
        local volume = p.volume - gene("volume", i) * p.volume_random * p.volume
        if (step * p.step_lines) % lpb == 0 then volume = volume + p.accent end
        if ghost then volume = volume * 0.35 end

        local event = {
          note = engine.pitch(p, gene("pitch", i)),
          volume = clamp(floor(volume + 0.5), 1, 127),
          delay = ticks % 256,
          ghost = ghost,
        }
        if hit and p.fx > 1 and gene("fx", i) < p.fx_amount then
          local kind = p.fx
          if kind == 5 then kind = 2 + min(2, floor(gene("fx_kind", i) * 3)) end
          event.fx, event.fx_amount = effect(kind, gene("fx_value", i), tpl)
        end
        events[line] = event
        order[#order + 1] = line
      end
    end
  end

  if p.length > 0 then
    for k, line in ipairs(order) do
      local off = line + p.length
      if off <= lines and off < (order[k + 1] or math.huge) then
        events[off] = { note = engine.NOTE_OFF, delay = events[line].delay }
      end
    end
  end
  return events
end

function engine.same(a, b)
  for _, pair in ipairs { { a, b }, { b, a } } do
    for line, x in pairs(pair[1]) do
      local y = pair[2][line]
      if not y or x.note ~= y.note or x.volume ~= y.volume or x.delay ~= y.delay
        or x.fx ~= y.fx or x.fx_amount ~= y.fx_amount then return false end
    end
  end
  return true
end

return engine

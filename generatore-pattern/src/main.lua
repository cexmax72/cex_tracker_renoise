-- Generatore di pattern: finestra, preferenze e scrittura nel brano.
-- La parte musicale sta in engine.lua.

local engine = require "engine"

local TITLE = "Generatore di pattern"
local MAX_SEED = 9999

---------------------------------------------------------------------------
-- Preferenze: tutti i parametri, salvati da Renoise insieme al tool

local initial = { mutation = 0.15, auto_write = false }
for name, value in pairs(engine.DEFAULTS) do initial[name] = value end

local prefs = renoise.Document.create("GeneratorePatternPreferences")(initial)
renoise.tool().preferences = prefs

local PRESETS = {
  { name = "Scegli...", values = {} },
  { name = "Cassa", values = {
    steps = 16, pulses = 4, rotation = 0, step_lines = 1, loop = 16, melody = 1,
    volume = 110, accent = 17, volume_random = 0.05, ghosts = 0, probability = 1,
    swing = 0, humanize = 0, length = 0, fx = 1 } },
  { name = "Hi-hat", values = {
    steps = 16, pulses = 11, rotation = 0, step_lines = 1, loop = 16, melody = 1,
    volume = 80, accent = 25, volume_random = 0.45, ghosts = 0.3, probability = 1,
    swing = 0.3, humanize = 0.1, length = 0, fx = 2, fx_amount = 0.12 } },
  { name = "Percussione polimetrica", values = {
    steps = 13, pulses = 5, rotation = 2, step_lines = 1, loop = 0, melody = 1,
    volume = 90, accent = 20, volume_random = 0.3, ghosts = 0.15, probability = 0.9,
    swing = 0, humanize = 0.1, length = 0, fx = 5, fx_amount = 0.15 } },
  { name = "Basso", values = {
    steps = 16, pulses = 9, rotation = 0, step_lines = 1, loop = 16, melody = 2,
    chaos = 0.4, scale = 9, octave = 2, range = 6, volume = 100, accent = 20,
    volume_random = 0.15, ghosts = 0, probability = 1, swing = 0, humanize = 0,
    length = 1, fx = 1 } },
  { name = "Melodia", values = {
    steps = 8, pulses = 5, rotation = 0, step_lines = 2, loop = 16, melody = 3,
    chaos = 0.35, scale = 5, octave = 4, range = 10, volume = 90, accent = 15,
    volume_random = 0.25, ghosts = 0, probability = 0.95, swing = 0, humanize = 0.05,
    length = 3, fx = 1 } },
  { name = "Orbita caotica", values = {
    steps = 16, pulses = 13, rotation = 0, step_lines = 1, loop = 0, melody = 5,
    chaos = 1, scale = 13, octave = 3, range = 15, volume = 85, accent = 20,
    volume_random = 0.4, ghosts = 0, probability = 0.9, swing = 0, humanize = 0.1,
    length = 1, fx = 1 } },
}

---------------------------------------------------------------------------
-- Stato

local mutations = engine.no_mutations()
local history = {}
local random = engine.rng(os.time(), 99)

local dialog, canvas, mutation_text
local loading_preset = false  -- un preset cambia molti parametri in un colpo solo
local pending_write = false
local shown_target = ""       -- destinazione mostrata nell'anteprima

local function status(message)
  renoise.app():show_status(TITLE .. ": " .. message)
end

local function params()
  local p = {}
  for name in pairs(engine.DEFAULTS) do p[name] = prefs[name].value end
  return p
end

---------------------------------------------------------------------------
-- Destinazione: la selezione, se sta tutta in una traccia, altrimenti la
-- traccia corrente per l'intero pattern. Si tocca una sola colonna di note.
-- Un semplice clic nel pattern crea una selezione di una linea: non conta.

local function target()
  local song = renoise.song()
  local result = {
    track = song.selected_track_index,
    first = 1,
    lines = song.selected_pattern.number_of_lines,
  }
  local column = song.selected_note_column_index
  local selection = song.selection_in_pattern
  if selection and selection.end_line > selection.start_line then
    if selection.start_track ~= selection.end_track then
      return nil, "la selezione copre più tracce, usane una sola"
    end
    result.track = selection.start_track
    result.first = selection.start_line
    result.lines = selection.end_line - selection.start_line + 1
    column = selection.start_column or column
  end
  local track = song:track(result.track)
  if track.type ~= renoise.Track.TRACK_TYPE_SEQUENCER then
    return nil, "seleziona una traccia normale, non Master, Send o gruppo"
  end
  -- 0, o oltre le colonne nota, quando il cursore e' su un effetto
  if column < 1 or column > track.visible_note_columns then column = 1 end
  result.column = column
  return result
end

local function render(destination)
  local transport = renoise.song().transport
  return engine.render(params(), destination.lines, mutations,
    { lpb = transport.lpb, tpl = transport.tpl })
end

local function write(description)
  local destination, problem = target()
  if not destination then return status(problem) end

  local song = renoise.song()
  local events = render(destination)
  local instrument = song.selected_instrument_index - 1
  song:describe_batch_undo(TITLE .. ": " .. description, 1000)

  local lines = song.selected_pattern:track(destination.track)
  local notes, any_delay, any_fx = 0, false, false
  for i = 1, destination.lines do
    local cell = lines:line(destination.first + i - 1):note_column(destination.column)
    local event = events[i]
    cell:clear()
    if event then
      cell.note_value = event.note
      cell.delay_value = event.delay
      if event.note ~= engine.NOTE_OFF then
        notes = notes + 1
        cell.instrument_value = instrument
        cell.volume_value = event.volume
      end
      if event.fx then
        cell.effect_number_string = event.fx
        cell.effect_amount_value = event.fx_amount
        any_fx = true
      end
      any_delay = any_delay or event.delay > 0
    end
  end

  local track = song:track(destination.track)
  track.volume_column_visible = true
  if any_delay then track.delay_column_visible = true end
  if any_fx then track.sample_effects_column_visible = true end
  status(("%d note su %s, colonna %d"):format(notes, track.name, destination.column))
end

---------------------------------------------------------------------------
-- Anteprima

local CANVAS_W, CANVAS_H = 512, 96

local function draw(ctx)
  local w, h = ctx.size.width, ctx.size.height
  ctx.fill_color = { 24, 26, 30 }
  ctx:fill_rect(0, 0, w, h)

  local destination = target()
  if not destination then return end
  local lpb = renoise.song().transport.lpb
  local cell = w / destination.lines
  for line = 0, destination.lines - 1, lpb do
    ctx.fill_color = line % (lpb * 4) == 0 and { 70, 74, 84 } or { 42, 45, 52 }
    ctx:fill_rect(line * cell, 0, 1, h)
  end

  local events = render(destination)
  local low, high = 119, 0
  for _, event in pairs(events) do
    if event.note ~= engine.NOTE_OFF then
      low, high = math.min(low, event.note), math.max(high, event.note)
    end
  end
  local row = math.min(12, (h - 8) / math.max(1, high - low + 1))
  local top = (h - row * (high - low + 1)) / 2
  for line, event in pairs(events) do
    if event.note ~= engine.NOTE_OFF then
      local level = 0.35 + 0.65 * event.volume / 127
      local r, g, b = 255, 170, 60
      if event.fx then r, g, b = 90, 200, 255 end
      if event.ghost then r, g, b = 170, 170, 180 end
      ctx.fill_color = {
        math.floor(r * level), math.floor(g * level), math.floor(b * level)
      }
      ctx:fill_rect((line - 1 + event.delay / 256) * cell,
        top + (high - event.note) * row, math.max(2, cell - 1), math.max(2, row - 1))
    end
  end
end

local function refresh()
  if not (dialog and dialog.visible) then return end
  canvas:update()
  mutation_text.text = #history == 0 and "Nessuna mutazione"
    or ("Mutazioni: %d"):format(#history)
end

---------------------------------------------------------------------------
-- Azioni

local function reset_mutations()
  mutations, history = engine.no_mutations(), {}
end

local function generate()
  write("genera")
  refresh()
end

local function new_seed()
  reset_mutations()
  prefs.seed.value = math.floor(random() * MAX_SEED) + 1
  write("nuovo seme")
  refresh()
end

local function mutate()
  local destination, problem = target()
  if not destination then return status(problem) end
  local n = engine.genome_length(params(), destination.lines)
  local before, previous = render(destination), mutations
  -- Alcune mutazioni non si sentono (per esempio l'altezza di un passo muto):
  -- riprova finche' il risultato cambia davvero.
  for _ = 1, 50 do
    mutations = engine.mutate(previous, n, prefs.mutation.value, random)
    if not engine.same(before, render(destination)) then break end
  end
  history[#history + 1] = previous
  write("muta")
  refresh()
end

local function step_back()
  if #history == 0 then return status("nessuna mutazione da annullare") end
  mutations = table.remove(history)
  write("mutazione precedente")
  refresh()
end

local function load_preset(index)
  loading_preset = true
  for name, value in pairs(PRESETS[index].values) do prefs[name].value = value end
  loading_preset = false
  reset_mutations()
  pending_write = prefs.auto_write.value
  refresh()
end

---------------------------------------------------------------------------
-- Finestra

for name in pairs(engine.DEFAULTS) do
  prefs[name]:add_notifier(function()
    if loading_preset or not (dialog and dialog.visible) then return end
    pending_write = prefs.auto_write.value
    refresh()
  end)
end

-- La scrittura automatica passa da qui, cosi' trascinare un cursore non
-- riscrive il pattern a ogni pixel.
local function on_idle()
  if not (dialog and dialog.visible) then
    pending_write = false
    renoise.tool().app_idle_observable:remove_notifier(on_idle)
    return
  end
  if pending_write then
    pending_write = false
    write("modifica dal vivo")
  end
  local d = target()
  local transport = renoise.song().transport
  local current = d and table.concat(
    { d.track, d.column, d.first, d.lines, transport.lpb, transport.tpl }, " ") or ""
  if current ~= shown_target then
    shown_target = current
    refresh()
  end
end

local function build_view()
  local vb = renoise.ViewBuilder()
  local LABEL, CONTROL = 82, 160

  local function labelled(label, control, tooltip)
    control.tooltip = tooltip or ""
    return vb:row { vb:text { text = label, width = LABEL }, control }
  end
  local function number(label, name, lo, hi, tooltip)
    return labelled(label, vb:valuebox {
      min = lo, max = hi, bind = prefs[name], width = 70 }, tooltip)
  end
  local function percent(label, name, tooltip)
    local readout = vb:text { width = 40 }
    local function show()
      readout.text = ("%d%%"):format(math.floor(prefs[name].value * 100 + 0.5))
    end
    show()
    return labelled(label, vb:row {
      vb:slider { min = 0, max = 1, default = initial[name], bind = prefs[name],
        width = CONTROL - 40, notifier = show },
      readout }, tooltip)
  end
  local function choice(label, name, items, tooltip)
    return labelled(label, vb:popup {
      items = items, bind = prefs[name], width = CONTROL }, tooltip)
  end
  local function panel(title, rows)
    local column = vb:column { style = "group", margin = 6, spacing = 3,
      vb:text { text = title, font = "bold", width = LABEL + CONTROL } }
    for _, row in ipairs(rows) do column:add_view(row) end
    return column
  end
  local function names(list)
    local out = {}
    for i, item in ipairs(list) do out[i] = item.name end
    return out
  end
  -- La nota fondamentale e' salvata 0-11, il menu conta da 1
  local root_popup = vb:popup { items = engine.NOTE_NAMES, width = 70,
    value = prefs.root.value + 1,
    notifier = function(index) prefs.root.value = index - 1 end }

  canvas = vb:canvas { width = CANVAS_W, height = CANVAS_H, mode = "plain", render = draw }
  mutation_text = vb:text { text = "Nessuna mutazione", width = 130 }

  local rhythm = panel("Ritmo", {
    number("Passi", "steps", 1, 64, "Lunghezza del ciclo ritmico"),
    number("Colpi", "pulses", 0, 64, "Colpi distribuiti in modo euclideo sui passi"),
    number("Rotazione", "rotation", 0, 63, "Sposta il ritmo in avanti"),
    number("Linee per passo", "step_lines", 1, 16),
    percent("Probabilità", "probability", "Quanti colpi sopravvivono"),
    percent("Note fantasma", "ghosts", "Note piano nei passi vuoti"),
    percent("Swing", "swing", "100% = terzina"),
    percent("Imprecisione", "humanize", "Piccoli ritardi casuali"),
  })
  local melody = panel("Melodia", {
    choice("Sorgente", "melody", engine.MELODIES),
    percent("Caos", "chaos", "Casuale: distanza dalla tonica. Passeggiata: ampiezza dei salti. "
      .. "Logistica e Hénon: da ciclico a caotico"),
    choice("Scala", "scale", names(engine.SCALES)),
    labelled("Tonica", root_popup),
    number("Ottava", "octave", 0, 9),
    number("Estensione", "range", 1, 28, "Gradi della scala disponibili"),
    number("Ripeti ogni", "loop", 0, 512,
      "Passi dopo cui le scelte casuali si ripetono; 0 = mai"),
    number("Durata", "length", 0, 64, "Linee prima del note-off; 0 = lascia suonare"),
  })
  local dynamics = panel("Volume", {
    number("Volume", "volume", 1, 127),
    number("Accento", "accent", 0, 127, "Aggiunto all'inizio di ogni battito"),
    percent("Variazione", "volume_random"),
  })
  local effects = panel("Effetti", {
    choice("Tipo", "fx", engine.FX, "Scritti nella colonna effetti della nota"),
    percent("Quantità", "fx_amount"),
    labelled("Seme", vb:valuebox { min = 1, max = MAX_SEED, bind = prefs.seed, width = 70 },
      "Stesso seme e stessi parametri = stesso pattern"),
  })

  return vb:column { margin = 8, spacing = 6,
    vb:row { spacing = 6,
      vb:text { text = "Preset", width = 50 },
      vb:popup { items = names(PRESETS), width = 180, notifier = function(index)
        load_preset(index)
        root_popup.value = prefs.root.value + 1
      end },
      vb:checkbox { bind = prefs.auto_write },
      vb:text { text = "Scrivi a ogni modifica" },
    },
    canvas,
    vb:row { spacing = 6, rhythm, melody },
    vb:row { spacing = 6, dynamics, effects },
    vb:row { spacing = 6,
      vb:button { text = "Genera", width = 100, height = 28, notifier = generate,
        midi_mapping = "Generatore di pattern:Genera",
        tooltip = "Scrive nella selezione, o in tutta la traccia" },
      vb:button { text = "Nuovo seme", width = 100, height = 28, notifier = new_seed,
        midi_mapping = "Generatore di pattern:Nuovo seme" },
      vb:button { text = "Muta", width = 100, height = 28, notifier = mutate,
        midi_mapping = "Generatore di pattern:Muta" },
      vb:button { text = "Indietro", width = 80, height = 28, notifier = step_back,
        tooltip = "Torna a prima dell'ultima mutazione" },
    },
    vb:row { spacing = 6,
      percent("Forza mutazione", "mutation", "Quanti passi cambiano a ogni Muta"),
      mutation_text,
    },
  }
end

local function show_dialog()
  if dialog and dialog.visible then return dialog:show() end
  local view = build_view()
  -- I tasti tornano a Renoise: barra spaziatrice e tastiera musicale funzionano
  dialog = renoise.app():show_custom_dialog(TITLE, view, function(_, key) return key end)
  local idle = renoise.tool().app_idle_observable
  if not idle:has_notifier(on_idle) then idle:add_notifier(on_idle) end
  refresh()
end

---------------------------------------------------------------------------
-- Menu, scorciatoie e MIDI

renoise.tool():add_menu_entry {
  name = "Main Menu:Tools:Generatore di pattern...", invoke = show_dialog }
renoise.tool():add_menu_entry {
  name = "Pattern Editor:Generatore di pattern...", invoke = show_dialog }
renoise.tool():add_keybinding {
  name = "Global:Generatore di pattern:Apri finestra", invoke = show_dialog }

for name, action in pairs {
  ["Genera"] = generate, ["Nuovo seme"] = new_seed,
  ["Muta"] = mutate, ["Indietro"] = step_back,
} do
  renoise.tool():add_keybinding {
    name = "Global:Generatore di pattern:" .. name,
    invoke = function(repeated) if not repeated then action() end end }
  renoise.tool():add_midi_mapping {
    name = "Generatore di pattern:" .. name,
    invoke = function(message) if message:is_trigger() then action() end end }
end

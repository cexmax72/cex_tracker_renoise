-- Comandi eseguiti sul brano. Ogni comando riceve gli argomenti gia' decodificati
-- e restituisce una tabella (o una stringa); gli errori usano fail().
--
-- Numerazione come la mostra Renoise: linee, posizioni della sequenza, pattern e
-- strumenti partono da 0; tracce, colonne e dispositivi da 1.
-- Regola: prima si controllano tutti gli argomenti, poi si tocca il brano, cosi'
-- un errore non lascia modifiche a meta'.

local json = require "json"
local engine = require "engine"

local commands = {}
local EMPTY_NOTE = 121

local function fail(message, ...) error(message:format(...), 0) end

---------------------------------------------------------------------------
-- Controllo degli argomenti

local function integer(value, name, lo, hi, default)
  if value == nil then
    if default ~= nil then return default end
    fail("manca '%s'", name)
  end
  if type(value) ~= "number" or value % 1 ~= 0 or value < lo or value > hi then
    fail("'%s' deve essere un intero tra %d e %d (ricevuto %s)", name, lo, hi, tostring(value))
  end
  return value
end

local function number(value, name, lo, hi)
  if type(value) ~= "number" or value < lo or value > hi then
    fail("'%s' deve essere un numero tra %g e %g (ricevuto %s)", name, lo, hi, tostring(value))
  end
  return value
end

local function text(value, name)
  if type(value) ~= "string" or value == "" then fail("'%s' deve essere un testo", name) end
  return value
end

local SEMITONES = { C = 0, D = 2, E = 4, F = 5, G = 7, A = 9, B = 11 }

local function parse_note(value)
  if type(value) == "number" then return integer(value, "note", 0, 120) end
  local s = tostring(value):upper()
  if s == "OFF" then return engine.NOTE_OFF end
  -- "BB4" e' Si bemolle: la seconda B e' un'alterazione
  local letter, accidental, octave = s:match("^([A-G])([#B%-]?)(%d)$")
  if not letter then fail("nota non valida '%s' (esempi: C-4, F#3, Bb2, OFF)", tostring(value)) end
  local note = octave * 12 + SEMITONES[letter]
    + (accidental == "#" and 1 or accidental == "B" and -1 or 0)
  return integer(note, "note", 0, 119)
end

-- "0R04" o "R04" -> "0R", 4
local function parse_fx(value)
  local s = tostring(value):upper()
  if #s == 3 then s = "0" .. s end
  local name, amount = s:match("^([0-9A-Z][0-9A-Z])(%x%x)$")
  if not name then fail("effetto non valido '%s' (esempi: 0R04, 0G20, ZT80)", tostring(value)) end
  return name, tonumber(amount, 16)
end

local function find_track(song, value, only_sequencer)
  local index = integer(value, "track", 1, #song.tracks, song.selected_track_index)
  local track = song:track(index)
  if only_sequencer and track.type ~= renoise.Track.TRACK_TYPE_SEQUENCER then
    fail("la traccia %d (%s) non contiene note", index, track.name)
  end
  return track, index
end

-- Restituisce pattern e indice (da 1); accetta 'sequence' o 'pattern' (da 0)
local function find_pattern(song, args)
  if args.sequence ~= nil then
    local length = #song.sequencer.pattern_sequence
    local index = song.sequencer:pattern(integer(args.sequence, "sequence", 0, length - 1) + 1)
    return song:pattern(index), index
  end
  local index = integer(args.pattern, "pattern", 0, #song.patterns - 1,
    song.selected_pattern_index - 1) + 1
  return song:pattern(index), index
end

local function find_instrument(song, value)
  local index = integer(value, "instrument", 0, #song.instruments - 1,
    song.selected_instrument_index - 1) + 1
  return song:instrument(index), index
end

local function describe(song, what) song:describe_undo("Claude: " .. what) end

---------------------------------------------------------------------------
-- Panoramica

local TRACK_TYPES = { [1] = "sequencer", [2] = "master", [3] = "send", [4] = "group" }

local function to_db(linear)
  local db = linear > 0 and 20 * math.log(linear) / math.log(10) or -200
  return math.floor(db * 100 + 0.5) / 100
end

function commands.status()
  local song = renoise.song()
  local transport = song.transport
  local out = {
    name = song.name, artist = song.artist, file = song.file_name,
    bpm = transport.bpm, lpb = transport.lpb, tpl = transport.tpl,
    playing = transport.playing, loop_pattern = transport.loop_pattern,
    selected = {
      sequence = song.selected_sequence_index - 1,
      pattern = song.selected_pattern_index - 1,
      line = song.selected_line_index - 1,
      track = song.selected_track_index,
      instrument = song.selected_instrument_index - 1,
    },
    sequence = json.array(), tracks = json.array(), instruments = json.array(),
  }
  if transport.playing then
    local pos = transport.playback_pos
    out.playback = { sequence = pos.sequence - 1, line = pos.line - 1 }
  end
  for i, pattern in ipairs(song.sequencer.pattern_sequence) do
    out.sequence[i] = { sequence = i - 1, pattern = pattern - 1,
      name = song:pattern(pattern).name, lines = song:pattern(pattern).number_of_lines }
  end
  for i, track in ipairs(song.tracks) do
    local devices = json.array()
    for d = 2, #track.devices do devices[d - 1] = track:device(d).display_name end
    out.tracks[i] = { track = i, name = track.name, type = TRACK_TYPES[track.type],
      muted = track.mute_state ~= renoise.Track.MUTE_STATE_ACTIVE, solo = track.solo_state,
      volume_db = to_db(track.postfx_volume.value),
      note_columns = track.visible_note_columns, devices = devices }
  end
  for i, instrument in ipairs(song.instruments) do
    local plugin = instrument.plugin_properties
    if instrument.name ~= "" or #instrument.samples > 0 or plugin.plugin_loaded then
      out.instruments[#out.instruments + 1] = { instrument = i - 1, name = instrument.name,
        samples = #instrument.samples, phrases = #instrument.phrases,
        plugin = plugin.plugin_loaded and plugin.plugin_device
          and plugin.plugin_device.name or nil }
    end
  end
  return out
end

function commands.set_song(args)
  local song = renoise.song()
  local bpm = args.bpm and number(args.bpm, "bpm", 32, 999)
  local lpb = args.lpb and integer(args.lpb, "lpb", 1, 256)
  local tpl = args.tpl and integer(args.tpl, "tpl", 1, 16)
  local name = args.name and text(args.name, "name")
  local artist = args.artist and text(args.artist, "artist")
  describe(song, "impostazioni del brano")
  if bpm then song.transport.bpm = bpm end
  if lpb then song.transport.lpb = lpb end
  if tpl then song.transport.tpl = tpl end
  if name then song.name = name end
  if artist then song.artist = artist end
  return { bpm = song.transport.bpm, lpb = song.transport.lpb, tpl = song.transport.tpl }
end

function commands.transport(args)
  local song = renoise.song()
  local transport = song.transport
  local action = text(args.action, "action")
  local sequence = args.sequence ~= nil and
    integer(args.sequence, "sequence", 0, #song.sequencer.pattern_sequence - 1) + 1
  if action ~= "play_song" and action ~= "loop_pattern" and action ~= "stop" then
    fail("azione sconosciuta '%s'", action)
  end
  if action == "stop" then
    transport:stop()
  else
    if sequence then song.selected_sequence_index = sequence end
    transport:trigger_sequence(sequence or song.selected_sequence_index)
    -- dopo trigger_sequence, che azzera il loop
    transport.loop_pattern = action == "loop_pattern"
  end
  return { ok = true }
end

---------------------------------------------------------------------------
-- Lettura e scrittura del pattern

local function note_cell(column)
  local parts = { column.note_string, column.instrument_string, column.volume_string,
    column.panning_string }
  parts[5] = column.delay_value > 0 and "d" .. column.delay_string or nil
  if column.effect_number_value ~= 0 or column.effect_amount_value ~= 0 then
    parts[#parts + 1] = column.effect_number_string .. column.effect_amount_string
  end
  return table.concat(parts, " ")
end

function commands.read_pattern(args)
  local song = renoise.song()
  local pattern, index = find_pattern(song, args)
  local first = integer(args.from_line, "from_line", 0, pattern.number_of_lines - 1, 0)
  local last = integer(args.to_line, "to_line", first, pattern.number_of_lines - 1,
    pattern.number_of_lines - 1)
  local wanted = json.array()
  if args.tracks then
    for i, track in ipairs(args.tracks) do
      wanted[i] = integer(track, "tracks", 1, #song.tracks)
    end
  else
    for i = 1, #song.tracks do wanted[i] = i end
  end

  local out = { ("Pattern %d, %d linee. Colonna: nota strumento(hex) volume(hex) panning(hex) "
    .. "[d ritardo(hex)] [effetto]; '/' separa le colonne, 'fx' gli effetti di traccia")
    :format(index - 1, pattern.number_of_lines) }
  for _, t in ipairs(wanted) do
    local track, data = song:track(t), pattern:track(t)
    local rows = {}
    if not data.is_empty then
      for l = first, last do
        local line = data:line(l + 1)
        if not line.is_empty then
          local cells, effects = {}, {}
          local last_used = 0
          for c = 1, track.max_note_columns do
            local column = line:note_column(c)
            if column.is_empty then cells[c] = "." else
              cells[c], last_used = note_cell(column), c
            end
          end
          for c = 1, track.max_effect_columns do
            local column = line:effect_column(c)
            if not column.is_empty then
              effects[#effects + 1] = ("%d:%s%s"):format(c, column.number_string,
                column.amount_string)
            end
          end
          rows[#rows + 1] = ("%3d| %s%s"):format(l, table.concat(cells, " / ", 1, last_used),
            #effects > 0 and " fx " .. table.concat(effects, " ") or "")
        end
      end
    end
    if #rows > 0 then
      out[#out + 1] = ("\nTraccia %d: %s"):format(t, track.name)
      out[#out + 1] = table.concat(rows, "\n")
    end
  end
  if #out == 1 then out[2] = "(vuoto)" end
  return table.concat(out, "\n")
end

function commands.write_pattern(args)
  local song = renoise.song()
  local pattern, pattern_index = find_pattern(song, args)
  local track, track_index = find_track(song, args.track)
  local sequencer = track.type == renoise.Track.TRACK_TYPE_SEQUENCER
  local total = pattern.number_of_lines
  local _, default_instrument = find_instrument(song, args.instrument)
  local notes, effects = args.notes or {}, args.effects or {}
  local loop = args.repeat_every
    and integer(args.repeat_every, "repeat_every", 1, total) or total

  if #notes > 0 and not sequencer then
    fail("la traccia %d (%s) non contiene note", track_index, track.name)
  end
  local cells, columns = {}, track.visible_note_columns
  for i, note in ipairs(notes) do
    if type(note) ~= "table" then fail("notes[%d] deve essere un oggetto", i) end
    local cell = {
      line = integer(note.line, "line", 0, loop - 1),
      column = integer(note.column, "column", 1, 12, 1),
      note = note.note ~= nil and parse_note(note.note) or nil,
      volume = note.volume and integer(note.volume, "volume", 0, 128),
      panning = note.panning and integer(note.panning, "panning", 0, 128),
      delay = note.delay and integer(note.delay, "delay", 0, 255),
    }
    if note.fx then cell.fx, cell.fx_amount = parse_fx(note.fx) end
    if note.instrument ~= nil then
      cell.instrument = integer(note.instrument, "instrument", 0, #song.instruments - 1)
    elseif cell.note and cell.note < 120 then
      cell.instrument = default_instrument - 1
    end
    columns = math.max(columns, cell.column)
    cells[i] = cell
  end
  local fx_cells, fx_columns = {}, track.visible_effect_columns
  for i, effect in ipairs(effects) do
    if type(effect) ~= "table" then fail("effects[%d] deve essere un oggetto", i) end
    local cell = { line = integer(effect.line, "line", 0, loop - 1),
      column = integer(effect.column, "column", 1, 8, 1) }
    cell.name, cell.amount = parse_fx(effect.fx)
    fx_columns = math.max(fx_columns, cell.column)
    fx_cells[i] = cell
  end
  local clear_from, clear_to
  if args.clear then
    clear_from = integer(args.clear_from, "clear_from", 0, total - 1, 0)
    clear_to = integer(args.clear_to, "clear_to", clear_from, total - 1, total - 1)
  end

  describe(song, "scrive nel pattern")
  local data = pattern:track(track_index)
  if clear_from then
    for l = clear_from, clear_to do data:line(l + 1):clear() end
  end
  if sequencer then track.visible_note_columns = columns end
  if fx_columns > track.visible_effect_columns then track.visible_effect_columns = fx_columns end

  local written = 0
  for start = 0, total - 1, loop do
    for _, cell in ipairs(cells) do
      if start + cell.line < total then
        local column = data:line(start + cell.line + 1):note_column(cell.column)
        if cell.note then
          column:clear()
          column.note_value = cell.note
          written = written + 1
        end
        if cell.instrument then column.instrument_value = cell.instrument end
        if cell.volume then column.volume_value = cell.volume end
        if cell.panning then column.panning_value = cell.panning end
        if cell.delay then column.delay_value = cell.delay end
        if cell.fx then
          column.effect_number_string = cell.fx
          column.effect_amount_value = cell.fx_amount
        end
      end
    end
    for _, cell in ipairs(fx_cells) do
      if start + cell.line < total then
        local column = data:line(start + cell.line + 1):effect_column(cell.column)
        column.number_string = cell.name
        column.amount_value = cell.amount
      end
    end
  end
  for _, cell in ipairs(cells) do
    if cell.volume then track.volume_column_visible = true end
    if cell.panning then track.panning_column_visible = true end
    if cell.delay then track.delay_column_visible = true end
    if cell.fx then track.sample_effects_column_visible = true end
  end
  return { pattern = pattern_index - 1, track = track_index, notes_written = written }
end

---------------------------------------------------------------------------
-- Generatore: stesso motore del tool "Generatore di pattern"

local GENERATOR_RANGES = {
  steps = { 1, 64 }, pulses = { 0, 64 }, rotation = { 0, 63 }, step_lines = { 1, 16 },
  loop = { 0, 512 }, root = { 0, 11 }, octave = { 0, 9 }, range = { 1, 28 },
  volume = { 1, 127 }, accent = { 0, 127 }, length = { 0, 64 }, seed = { 1, 9999 },
}
local GENERATOR_FRACTIONS = { "probability", "ghosts", "chaos", "volume_random", "swing",
  "humanize", "fx_amount" }

local function index_of(list, value, name)
  for i, item in ipairs(list) do
    if (type(item) == "table" and item.name or item) == value then return i end
  end
  fail("'%s' sconosciuto: %s", name, tostring(value))
end

function commands.generate(args)
  local song = renoise.song()
  local pattern, pattern_index = find_pattern(song, args)
  local track, track_index = find_track(song, args.track, true)
  local column = integer(args.column, "column", 1, 12, 1)
  local _, instrument = find_instrument(song, args.instrument)
  local first = integer(args.from_line, "from_line", 0, pattern.number_of_lines - 1, 0)
  local last = integer(args.to_line, "to_line", first, pattern.number_of_lines - 1,
    pattern.number_of_lines - 1)

  local p = {}
  for name, default in pairs(engine.DEFAULTS) do p[name] = default end
  for name, range in pairs(GENERATOR_RANGES) do
    p[name] = integer(args[name], name, range[1], range[2], p[name])
  end
  for _, name in ipairs(GENERATOR_FRACTIONS) do
    if args[name] ~= nil then p[name] = number(args[name], name, 0, 1) end
  end
  if args.scale then p.scale = index_of(engine.SCALES, args.scale, "scale") end
  if args.melody then p.melody = index_of(engine.MELODIES, args.melody, "melody") end
  if args.fx then p.fx = index_of(engine.FX, args.fx, "fx") end

  local lines = last - first + 1
  local events = engine.render(p, lines, nil,
    { lpb = song.transport.lpb, tpl = song.transport.tpl })

  describe(song, "genera un pattern")
  track.visible_note_columns = math.max(track.visible_note_columns, column)
  local data, notes = pattern:track(track_index), 0
  for i = 1, lines do
    local cell, event = data:line(first + i):note_column(column), events[i]
    cell:clear()
    if event then
      cell.note_value = event.note
      cell.delay_value = event.delay
      if event.delay > 0 then track.delay_column_visible = true end
      if event.note ~= engine.NOTE_OFF then
        cell.instrument_value = instrument - 1
        cell.volume_value = event.volume
        notes = notes + 1
      end
      if event.fx then
        cell.effect_number_string = event.fx
        cell.effect_amount_value = event.fx_amount
        track.sample_effects_column_visible = true
      end
    end
  end
  track.volume_column_visible = true
  return { pattern = pattern_index - 1, track = track_index, notes_written = notes }
end

---------------------------------------------------------------------------
-- Sequenza

function commands.sequence(args)
  local song = renoise.song()
  local sequencer = song.sequencer
  local count = #sequencer.pattern_sequence
  local action = text(args.action, "action")
  local position = integer(args.sequence, "sequence", 0, count - 1,
    song.selected_sequence_index - 1) + 1
  local lines = args.lines and integer(args.lines, "lines", 1, 512)
  local name = args.name and text(args.name, "name")

  if action == "add" then
    describe(song, "aggiunge un pattern")
    -- senza posizione si aggiunge in fondo
    position = args.sequence ~= nil and position + 1 or count + 1
    sequencer:insert_new_pattern_at(position)
  elseif action == "duplicate" then
    describe(song, "duplica un pattern")
    sequencer:clone_range(position, position)
    position = position + 1
  elseif action == "delete" then
    if count == 1 then fail("la sequenza deve avere almeno un pattern") end
    describe(song, "elimina una posizione della sequenza")
    sequencer:delete_sequence_at(position)
    return { length = #sequencer.pattern_sequence }
  elseif action == "edit" then
    if not lines and not name then fail("indica 'lines' o 'name'") end
    describe(song, "modifica un pattern")
  elseif action ~= "select" then
    fail("azione sconosciuta '%s'", action)
  end
  local index = sequencer:pattern(position)
  if lines then song:pattern(index).number_of_lines = lines end
  if name then song:pattern(index).name = name end
  song.selected_sequence_index = position
  return { sequence = position - 1, pattern = index - 1,
    lines = song:pattern(index).number_of_lines }
end

---------------------------------------------------------------------------
-- Tracce

function commands.track(args)
  local song = renoise.song()
  local action = text(args.action, "action")
  local name = args.name and text(args.name, "name")
  local volume = args.volume_db and 10 ^ (number(args.volume_db, "volume_db", -200, 3) / 20)
  local panning = args.panning and number(args.panning, "panning", -1, 1)
  local color
  if args.color then
    local r, g, b = tostring(args.color):match("^#?(%x%x)(%x%x)(%x%x)$")
    if not r then fail("colore non valido '%s' (esempio: #ff8800)", tostring(args.color)) end
    color = { tonumber(r, 16), tonumber(g, 16), tonumber(b, 16) }
  end

  local track, index
  if action == "add" then
    describe(song, "aggiunge una traccia")
    index = song.sequencer_track_count + 1
    track = song:insert_track_at(index)
  elseif action == "edit" then
    track, index = find_track(song, args.track)
    if args.mute ~= nil and track.type == renoise.Track.TRACK_TYPE_MASTER then
      fail("la traccia Master non si puo' silenziare")
    end
    describe(song, "modifica una traccia")
  elseif action == "delete" then
    if args.track == nil then fail("per eliminare indica 'track'") end
    track, index = find_track(song, args.track, true)
    if song.sequencer_track_count == 1 then fail("deve restare almeno una traccia") end
    describe(song, "elimina una traccia")
    song:delete_track_at(index)
    return { deleted = index }
  else
    fail("azione sconosciuta '%s'", action)
  end
  if name then track.name = name end
  if color then track.color = color end
  if volume then
    local parameter = track.postfx_volume
    parameter.value = math.min(parameter.value_max, args.volume_db <= -200 and 0 or volume)
  end
  if panning then track.postfx_panning.value = (panning + 1) / 2 end
  if args.mute == true then track:mute() elseif args.mute == false then track:unmute() end
  if args.solo ~= nil then track.solo_state = args.solo == true end
  song.selected_track_index = index
  return { track = index, name = track.name, volume_db = to_db(track.postfx_volume.value) }
end

---------------------------------------------------------------------------
-- Effetti delle tracce

local function parameters_of(device)
  local out = json.array()
  for i, parameter in ipairs(device.parameters) do
    out[i] = { index = i, name = parameter.name, value = parameter.value,
      text = parameter.value_string, min = parameter.value_min, max = parameter.value_max }
  end
  return out
end

function commands.device(args)
  local song = renoise.song()
  local track, track_index = find_track(song, args.track)
  local action = text(args.action, "action")

  if action == "list_available" then
    local query = (args.query or ""):lower()
    local found, total = json.array(), 0
    for _, info in ipairs(track.available_device_infos) do
      if (info.name .. " " .. info.path):lower():find(query, 1, true) then
        total = total + 1
        if total <= 60 then found[total] = { name = info.name, path = info.path } end
      end
    end
    return { total = total, devices = found }
  end

  if action == "add" then
    local wanted, path = text(args.name, "name"):lower(), nil
    for _, info in ipairs(track.available_device_infos) do
      if info.path:lower() == wanted then path = info.path break end
      if not path and (info.name:lower() == wanted or info.short_name:lower() == wanted) then
        path = info.path
      end
    end
    if not path then fail("effetto '%s' non trovato: cercalo con list_available", args.name) end
    local position = integer(args.device, "device", 2, #track.devices + 1, #track.devices + 1)
    describe(song, "aggiunge un effetto")
    local device = track:insert_device_at(path, position)
    return { track = track_index, device = position, name = device.display_name,
      parameters = parameters_of(device) }
  end

  local index = integer(args.device, "device", 1, #track.devices)
  local device = track:device(index)
  if action == "read" then
    return { name = device.display_name, active = device.is_active,
      parameters = parameters_of(device) }
  elseif action == "delete" then
    if index == 1 then fail("il mixer (dispositivo 1) non si puo' eliminare") end
    describe(song, "elimina un effetto")
    track:delete_device_at(index)
    return { deleted = index }
  elseif action == "edit" then
    local changes = {}
    for i, change in ipairs(args.parameters or {}) do
      local parameter
      for n, candidate in ipairs(device.parameters) do
        if n == change.parameter or candidate.name == change.parameter then
          parameter = candidate
          break
        end
      end
      if not parameter then fail("parametro '%s' non trovato", tostring(change.parameter)) end
      changes[i] = { parameter,
        number(change.value, parameter.name, parameter.value_min, parameter.value_max) }
    end
    if args.active ~= nil and index == 1 then fail("il mixer non si puo' disattivare") end
    describe(song, "regola un effetto")
    for _, change in ipairs(changes) do change[1].value = change[2] end
    if args.active ~= nil then device.is_active = args.active == true end
    local result = json.array()
    for i, change in ipairs(changes) do
      result[i] = { name = change[1].name, value = change[1].value, text = change[1].value_string }
    end
    return { changed = result, active = device.is_active }
  end
  fail("azione sconosciuta '%s'", action)
end

---------------------------------------------------------------------------
-- Caricamento di strumenti, campioni e catene di effetti

local function is_free(instrument)
  return instrument.name == "" and #instrument.samples == 0
    and not instrument.plugin_properties.plugin_loaded
end

local SAMPLES = { wav = true, aif = true, aiff = true, flac = true, ogg = true, mp3 = true }

function commands.load(args)
  local song = renoise.song()
  local path = text(args.path, "path")
  if not io.exists(path) then fail("file non trovato: %s", path) end
  local extension = (path:match("%.(%w+)$") or ""):lower()
  local base = path:match("([^/\\]+)%.%w+$") or path

  if extension == "xrnt" then
    local track, index = find_track(song, args.track)
    describe(song, "carica una catena di effetti")
    song.selected_track_index = index
    if not renoise.app():load_track_device_chain(path) then fail("Renoise non ha caricato %s", path) end
    return { track = index, name = track.name, devices = #track.devices - 1 }
  end
  if extension ~= "xrni" and not SAMPLES[extension] then
    fail("tipo di file non gestito: .%s", extension)
  end

  local note = args.map_note ~= nil and parse_note(args.map_note)
  if note == 120 then fail("'map_note' deve essere una nota") end
  local add = args.add_to_instrument == true and SAMPLES[extension]
  local instrument, index
  if args.instrument ~= nil then
    -- si puo' indicare anche lo slot subito dopo l'ultimo
    index = integer(args.instrument, "instrument", 0, math.min(#song.instruments, 254)) + 1
    if index <= #song.instruments then
      instrument = song:instrument(index)
      if not is_free(instrument) and not add and args.replace ~= true then
        fail("lo strumento %d (%s) e' occupato: usa replace, add_to_instrument o un altro slot",
          index - 1, instrument.name)
      end
    end
  elseif add then
    instrument, index = find_instrument(song)
  else
    for i, candidate in ipairs(song.instruments) do
      if is_free(candidate) then instrument, index = candidate, i break end
    end
    index = index or #song.instruments + 1
    if index > 255 then fail("non ci sono slot strumento liberi") end
  end

  describe(song, "carica " .. base)
  if not instrument then instrument = song:insert_instrument_at(index) end
  song.selected_instrument_index = index
  local loaded
  if extension == "xrni" then
    loaded = renoise.app():load_instrument(path)
  else
    if not add then instrument:clear() end
    local position = #instrument.samples + 1
    instrument:insert_sample_at(position)
    song.selected_sample_index = position
    loaded = renoise.app():load_instrument_sample(path)
    if loaded then
      if instrument.name == "" then instrument.name = base end
      if note then
        local mapping = instrument:sample(position).sample_mapping
        mapping.base_note = note
        mapping.note_range = { note, note }
      end
    else
      instrument:delete_sample_at(position)
    end
  end
  if not loaded then fail("Renoise non ha caricato %s", path) end
  instrument = song:instrument(index)
  return { instrument = index - 1, name = instrument.name, samples = #instrument.samples }
end

---------------------------------------------------------------------------
-- Annulla e ripeti

function commands.undo(args)
  local song = renoise.song()
  local redo = args.redo == true
  local done = 0
  for _ = 1, integer(args.times, "times", 1, 50, 1) do
    if not (redo and song:can_redo() or not redo and song:can_undo()) then break end
    if redo then song:redo() else song:undo() end
    done = done + 1
  end
  return { done = done, action = redo and "redo" or "undo" }
end

return commands

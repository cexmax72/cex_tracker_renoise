-- Processi CDP: elabora il campione selezionato con i programmi del Composers
-- Desktop Project. Il catalogo dei processi sta in processes.lua.

local processes = require "processes"

local TITLE = "Processi CDP"
local TIMEOUT = 180       -- secondi
local SETTLE = 0.3        -- dalla fine del lavoro alla chiusura del processo
local DESTINATIONS = { "Nuovo strumento", "Aggiungi allo strumento", "Sostituisci il campione" }
local NEW_INSTRUMENT, SAME_INSTRUMENT, REPLACE = 1, 2, 3
local MAX_PARAMS = 4

local prefs = renoise.Document.create("ProcessiCDPPreferences") {
  folder = "", process = 1, destination = NEW_INSTRUMENT, normalize = true,
}
renoise.tool().preferences = prefs

local dialog, job
local views = {}
local values = {}  -- parametri per processo, conservati finche' Renoise e' aperto

local function show(message)
  renoise.app():show_status(TITLE .. ": " .. message)
  if dialog and dialog.visible then views.status.text = message end
end

local function current()
  local index = math.max(1, math.min(#processes.list, prefs.process.value))
  values[index] = values[index] or processes.defaults(processes.list[index])
  return processes.list[index], values[index]
end

---------------------------------------------------------------------------
-- Cartella di CDP: quella scelta, altrimenti si cerca nel PATH

local function has_cdp(folder)
  return folder ~= "" and io.exists(folder .. "\\pvoc.exe")
end

local function find_cdp()
  if has_cdp(prefs.folder.value) then return prefs.folder.value end
  for folder in (os.getenv("PATH") or ""):gmatch("[^;]+") do
    folder = folder:gsub('"', ""):gsub("[\\/]+$", "")
    if has_cdp(folder) then return folder end
  end
end

local function choose_folder()
  local path = renoise.app():prompt_for_path("Cartella dei programmi CDP (contiene pvoc.exe)")
  if path == "" then return end
  path = path:gsub("[\\/]+$", "")
  if not has_cdp(path) then
    return renoise.app():show_warning("In questa cartella non c'è pvoc.exe:\n" .. path)
  end
  prefs.folder.value = path
  show("CDP trovato")
end

---------------------------------------------------------------------------
-- File di lavoro

local function read_file(name)
  local file = io.open(name, "rb")
  if not file then return "" end
  local text = file:read("*a")
  file:close()
  return text
end

local function clean_up(folder)
  for _, name in ipairs(os.filenames(folder)) do os.remove(folder .. "\\" .. name) end
  os.remove(folder)
end

local EXPLANATIONS = {
  { "too short", "il campione è troppo corto per questi valori" },
  { "contains no data", "il campione è troppo corto per questi valori" },
  { "Insufficient memory", "memoria insufficiente per CDP" },
}

local function explain(program, log)
  for _, pair in ipairs(EXPLANATIONS) do
    if log:find(pair[1], 1, true) then return pair[2] end
  end
  local last
  for message in log:gmatch("ERROR: ([^\r\n]+)") do last = message end
  return ("il programma '%s' non è riuscito%s"):format(program, last and " (" .. last .. ")" or "")
end

---------------------------------------------------------------------------
-- Risultato

-- Silenzio o valori non numerici (0/0 nella normalizzazione del silenzio)
local function is_silent(buffer)
  local frames = buffer.number_of_frames
  local step = math.max(1, math.floor(frames / 20000))
  for channel = 1, buffer.number_of_channels do
    for frame = 1, frames, step do
      local v = buffer:sample_data(channel, frame)
      if v ~= v then return true end
      if math.abs(v) > 0.0005 then return false end
    end
  end
  return true
end

local COPIED = { "panning", "volume", "transpose", "fine_tune", "interpolation_mode",
  "oversample_enabled", "new_note_action", "mute_group", "autofade" }

local function find_sample(song, wanted)
  for i, instrument in ipairs(song.instruments) do
    for s, sample in ipairs(instrument.samples) do
      if rawequal(sample, wanted) then return i, s end
    end
  end
end

local function insert_result(finished)
  local song = renoise.song()
  local file = finished.folder .. "\\result.wav"
  -- mentre CDP lavorava il campione puo' essere stato spostato o eliminato
  local index, sample_index = find_sample(song, finished.sample)
  local destination = index and finished.destination or NEW_INSTRUMENT
  song:describe_undo("CDP: " .. finished.title)

  if destination == REPLACE then
    if not finished.sample.sample_buffer:load_from(file) then return nil, "caricamento non riuscito" end
    if is_silent(finished.sample.sample_buffer) then
      song:undo()
      return nil, "il risultato è silenzioso, campione lasciato com'era"
    end
    return "campione sostituito"
  end

  local instrument, position
  if destination == SAME_INSTRUMENT then
    instrument, position = song:instrument(index), sample_index + 1
  else
    if #song.instruments >= renoise.Song.MAX_NUMBER_OF_INSTRUMENTS then
      return nil, "non ci sono slot strumento liberi"
    end
    index, position = (index or song.selected_instrument_index) + 1, 1
    instrument = song:insert_instrument_at(index)
  end
  local sample = instrument:insert_sample_at(position)
  local loaded = sample.sample_buffer:load_from(file)
  if not loaded or is_silent(sample.sample_buffer) then
    if destination == SAME_INSTRUMENT then instrument:delete_sample_at(position)
    else song:delete_instrument_at(index) end
    return nil, loaded and "il risultato è silenzioso, prova altri valori" or "caricamento non riuscito"
  end
  sample.name = finished.name
  for name, value in pairs(finished.settings) do sample[name] = value end
  sample.sample_mapping.base_note = finished.base_note
  if destination == NEW_INSTRUMENT then instrument.name = finished.name end
  song.selected_instrument_index = index
  song.selected_sample_index = position
  return "creato " .. finished.name
end

---------------------------------------------------------------------------
-- Esecuzione in background: Renoise resta utilizzabile

-- Chiudere un processo ancora vivo ferma Renoise finche' non termina: quelli dei
-- lavori abbandonati restano aperti qui.
local abandoned = {}

local watch

local function finish_job()
  local finished = job
  job = nil
  renoise.tool().app_idle_observable:remove_notifier(watch)
  if dialog and dialog.visible then views.run.text = "Elabora" end
  return finished
end

watch = function()
  if not job then return end
  if not io.exists(job.folder .. "\\done.txt") then
    if os.clock() - job.started > job.limit then
      -- i programmi potrebbero essere ancora vivi: i file restano dove sono
      abandoned[#abandoned + 1] = finish_job().process
      show("CDP non ha finito in tempo, elaborazione abbandonata")
    end
    return
  end
  job.done = job.done or os.clock()
  if os.clock() - job.done < SETTLE then return end
  local finished = finish_job()
  finished.process:close()
  local result = read_file(finished.folder .. "\\done.txt"):match("%S+") or ""
  local message, problem
  if result ~= "ok" then
    problem = explain(result, read_file(finished.folder .. "\\log.txt"))
  else
    message, problem = insert_result(finished)
  end
  clean_up(finished.folder)
  show(message and "fatto, " .. message or "non riuscito: " .. problem)
end

-- I programmi gia' partiti finiscono per conto loro, il risultato si ignora
local function abandon(reason)
  abandoned[#abandoned + 1] = finish_job().process
  show(reason)
end

local function run()
  if job then return show("c'è già un'elaborazione in corso") end
  local folder = find_cdp()
  if not folder then
    return show("programmi CDP non trovati: indica la cartella con il pulsante CDP...")
  end
  local song = renoise.song()
  local sample = song.selected_sample
  local buffer = sample and sample.sample_buffer
  if not (buffer and buffer.has_sample_data) then return show("seleziona un campione") end

  local process, chosen = current()
  local p = processes.clean(process, chosen)
  local info = { frames = buffer.number_of_frames, rate = buffer.sample_rate,
    channels = buffer.number_of_channels, duration = buffer.number_of_frames / buffer.sample_rate }
  local seconds = processes.output_seconds(process, p, info)
  if math.max(seconds, info.duration) > processes.MAX_OUTPUT_SECONDS then
    return show(("il suono sarebbe di %d secondi, il massimo è %d")
      :format(math.ceil(math.max(seconds, info.duration)), processes.MAX_OUTPUT_SECONDS))
  end
  local destination = prefs.destination.value
  local sliced = #song.selected_instrument.samples[1].slice_markers > 0
  if sliced and destination ~= NEW_INSTRUMENT then
    return show("lo strumento è diviso in slice: usa la destinazione Nuovo strumento")
  end

  local work = os.tmpname("cdp")
  os.remove(work)
  if not os.mkdir(work) then return show("non riesco a creare la cartella di lavoro") end
  local file = io.open(work .. "\\job.cmd", "wb")
  if not file or not buffer:save_as(work .. "\\in.wav", "wav") then
    if file then file:close() end
    clean_up(work)
    return show("non riesco a scrivere i file di lavoro")
  end
  file:write(processes.script(process, p, info, folder, prefs.normalize.value))
  file:close()

  local base = sample.name ~= "" and sample.name or song.selected_instrument.name
  local settings = {}
  for _, name in ipairs(COPIED) do settings[name] = sample[name] end
  -- io.popen e non os.execute, che ferma Renoise per piu' di 5 secondi. La finestra
  -- di CDP resta ridotta a icona: chiuderla interromperebbe il lavoro.
  local process_handle = io.popen(('start "CDP" /min cmd /d /c "%s\\job.cmd"'):format(work))
  if not process_handle then
    clean_up(work)
    return show("non riesco ad avviare CDP")
  end
  job = { folder = work, process = process_handle, started = os.clock(), limit = TIMEOUT, sample = sample,
    destination = destination, title = process.name, settings = settings,
    base_note = sample.sample_mapping.base_note,
    name = (base ~= "" and base .. " - " or "") .. process.name:gsub("^.-: ", "") }
  if dialog and dialog.visible then views.run.text = "Annulla" end
  show("elaborazione in corso...")
  renoise.tool().app_idle_observable:add_notifier(watch)
end

---------------------------------------------------------------------------
-- Finestra

local function format_value(param, value)
  return (param.integer and ("%d"):format(value) or ("%.2f"):format(value)) .. param.unit
end

local function refresh()
  if not views.about then return end
  local process, chosen = current()
  views.about.text = process.about
  for i = 1, MAX_PARAMS do
    local row, param = views.rows[i], process.params[i]
    row.view.visible = param ~= nil
    if param then
      row.label.text = param.label
      row.param = nil  -- niente notifiche mentre si sposta il cursore
      row.slider.value = (chosen[param.name] - param.min) / (param.max - param.min)
      row.param = param
      row.readout.text = format_value(param, chosen[param.name])
    end
  end
end

local function randomize()
  local process, chosen = current()
  for _, param in ipairs(process.params) do
    -- il quadrato favorisce i valori bassi, dove di solito c'e' piu' musica
    local v = param.min + (param.max - param.min) * math.random() ^ 2
    chosen[param.name] = param.integer and math.floor(v + 0.5) or v
  end
  refresh()
end

local function build_view()
  local vb = renoise.ViewBuilder()
  local names = {}
  for i, process in ipairs(processes.list) do names[i] = process.name end
  views = { rows = {} }

  local parameters = vb:column { style = "group", margin = 6, spacing = 3 }
  views.about = vb:multiline_text { width = 380, height = 34, text = "" }
  parameters:add_view(views.about)
  for i = 1, MAX_PARAMS do
    local row = {}
    row.label = vb:text { width = 110, text = "" }
    row.readout = vb:text { width = 90, text = "" }
    row.slider = vb:slider { width = 180, min = 0, max = 1, value = 0, notifier = function(position)
      if not row.param then return end
      local _, chosen = current()
      local v = row.param.min + (row.param.max - row.param.min) * position
      chosen[row.param.name] = row.param.integer and math.floor(v + 0.5) or v
      row.readout.text = format_value(row.param, chosen[row.param.name])
    end }
    row.view = vb:row { row.label, row.slider, row.readout }
    views.rows[i] = row
    parameters:add_view(row.view)
  end

  views.run = vb:button { text = "Elabora", width = 110, height = 28, notifier = function()
    if job then abandon("annullato") else run() end
  end, tooltip = "Elabora il campione selezionato, o annulla l'elaborazione" }
  views.status = vb:text { width = 390, text = "" }

  return vb:column { margin = 8, spacing = 6,
    vb:row { vb:text { text = "Processo", width = 70 },
      vb:popup { items = names, width = 250, value = prefs.process.value, notifier = function(index)
        prefs.process.value = index
        refresh()
      end } },
    parameters,
    vb:row { vb:text { text = "Risultato", width = 70 },
      vb:popup { items = DESTINATIONS, width = 170, bind = prefs.destination },
      vb:space { width = 10 },
      vb:checkbox { bind = prefs.normalize },
      vb:text { text = "Normalizza" } },
    vb:row { spacing = 6, views.run,
      vb:button { text = "Valori a caso", width = 100, height = 28, notifier = randomize },
      vb:button { text = "CDP...", width = 60, height = 28, notifier = choose_folder,
        tooltip = "Cartella dei programmi CDP" } },
    views.status,
  }
end

local function show_dialog()
  if dialog and dialog.visible then return dialog:show() end
  if prefs.process.value > #processes.list then prefs.process.value = 1 end
  local view = build_view()
  dialog = renoise.app():show_custom_dialog(TITLE, view, function(_, key) return key end)
  refresh()
  views.run.text = job and "Annulla" or "Elabora"
  views.status.text = job and "elaborazione in corso..." or find_cdp() and "Pronto"
    or "Programmi CDP non trovati: indica la cartella con il pulsante CDP..."
end

for _, menu in ipairs { "Main Menu:Tools", "Sample Editor", "Sample Navigator" } do
  renoise.tool():add_menu_entry { name = menu .. ":Processi CDP...", invoke = show_dialog }
end
renoise.tool():add_keybinding {
  name = "Global:Processi CDP:Apri finestra", invoke = show_dialog }
renoise.tool():add_keybinding { name = "Global:Processi CDP:Elabora",
  invoke = function(repeated) if not repeated then run() end end }

-- Un altro brano: il campione di partenza non esiste piu'
renoise.tool().app_release_document_observable:add_notifier(function()
  if job then
    abandon("elaborazione abbandonata, il brano è cambiato")
  end
end)

-- Libreria di phrase: aggiunge allo strumento selezionato uno script della cartella
-- script\. Titolo e descrizione si leggono dal commento in testa a ogni file.

local TITLE = "Libreria di phrase"

local CATALOG = {
  { "Arpeggi", { "arpeggio-accordo", "arpeggio-polimetrico", "arpeggio-probabile" } },
  { "Ritmi", { "euclideo-fantasma", "hihat-vivo", "break-spezzato", "palla-che-rimbalza",
    "automa-cellulare" } },
  { "Sequenze", { "macchina-di-turing", "mappa-logistica", "orbita-henon", "basso-acido",
    "accordi-alla-deriva", "fasi" } },
}

local dialog, status
local selected = 1
local entries

local function show(message)
  renoise.app():show_status(TITLE .. ": " .. message)
  if dialog and dialog.visible then status.text = message end
end

local function load_entry(category, name)
  local file = assert(io.open(renoise.tool().bundle_path .. "script/" .. name .. ".lua", "rb"))
  local text = file:read("*a"):gsub("\r", "")
  file:close()
  local lines = {}
  for line in (text:gsub("\n*$", "\n")):gmatch("(.-)\n") do lines[#lines + 1] = line end
  local header = text:match("^%-%-%[%[\n(.-)%-%-%]%]")
  local title, about = header:match("^%s*(.-)\n(.*)$")
  about = about:gsub("\n  ", "\n"):gsub("^%s+", ""):gsub("%s+$", "")
  return { category = category, title = title, about = about, lines = lines }
end

local function library()
  if not entries then
    entries = {}
    for _, group in ipairs(CATALOG) do
      for _, name in ipairs(group[2]) do entries[#entries + 1] = load_entry(group[1], name) end
    end
  end
  return entries
end

local function add_phrase(entry)
  local song = renoise.song()
  local instrument = song.selected_instrument
  if #instrument.phrases >= renoise.Instrument.MAX_NUMBER_OF_PHRASES then
    return show("lo strumento ha già il numero massimo di phrase")
  end
  song:describe_undo("Phrase: " .. entry.title)
  local index = song.selected_phrase_index + 1
  local phrase = instrument:insert_phrase_at(index)
  phrase.playback_mode = renoise.InstrumentPhrase.PLAY_SCRIPT
  phrase.key_tracking = renoise.InstrumentPhrase.KEY_TRACKING_TRANSPOSE
  phrase.base_note = 48
  phrase.script.paragraphs = entry.lines
  phrase.script:commit()
  phrase.name = entry.title -- per ultimo: cambiare modalità ripristina il nome
  instrument.phrase_playback_mode = renoise.Instrument.PHRASES_PLAY_SELECTIVE
  song.selected_phrase_index = index
  if #instrument.samples == 0 and not instrument.plugin_properties.plugin_loaded then
    show("aggiunta, ma lo strumento è vuoto: carica un suono per sentirla")
  else
    show("aggiunta " .. entry.title .. ", tieni premuto un tasto")
  end
  return phrase
end

local function open_editor()
  local window = renoise.app().window
  window.active_middle_frame = renoise.ApplicationWindow.MIDDLE_FRAME_INSTRUMENT_PHRASE_EDITOR
end

local function show_dialog()
  if dialog and dialog.visible then return dialog:show() end
  local vb = renoise.ViewBuilder()
  local names = {}
  for i, entry in ipairs(library()) do names[i] = entry.category .. ": " .. entry.title end
  local about = vb:multiline_text { width = 420, height = 150, text = entries[selected].about }
  status = vb:text { width = 420, text = "Scegli uno strumento e una phrase" }
  local view = vb:column { margin = 8, spacing = 6,
    vb:popup { width = 420, items = names, value = selected, notifier = function(index)
      selected = index
      about.text = entries[index].about
    end },
    vb:column { style = "group", margin = 6, about },
    vb:row { spacing = 6,
      vb:button { text = "Aggiungi allo strumento", width = 170, height = 28,
        notifier = function() add_phrase(entries[selected]) end },
      vb:button { text = "Apri l'editor delle phrase", width = 170, height = 28,
        notifier = open_editor, tooltip = "Parametri e codice della phrase selezionata" } },
    status,
  }
  dialog = renoise.app():show_custom_dialog(TITLE, view, function(_, key) return key end)
end

renoise.tool():add_menu_entry { name = "Main Menu:Tools:Libreria di phrase...", invoke = show_dialog }
renoise.tool():add_keybinding { name = "Global:Libreria di phrase:Apri finestra", invoke = show_dialog }

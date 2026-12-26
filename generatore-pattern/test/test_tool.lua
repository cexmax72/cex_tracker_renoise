-- Carica main.lua contro un finto Renoise che rifiuta proprieta' sconosciute.
local function check(ok, what) if not ok then error("FALLITO: " .. what, 2) end end
local function strict(name, t, validate)
  return setmetatable({}, {
    __index = function(_, k) if t[k] == nil then error(name.."."..tostring(k).." non esiste", 2) end return t[k] end,
    __newindex = function(_, k, v)
      if t[k] == nil then error(name.."."..tostring(k).." non esiste", 2) end
      if validate then validate(k, v) end
      t[k] = v end })
end
local function observable()
  local fs = {}
  return { fs = fs,
    add_notifier = function(_, f) fs[#fs+1] = f end,
    remove_notifier = function(_, f) for i, g in ipairs(fs) do if f == g then table.remove(fs, i) end end end,
    has_notifier = function(_, f) for _, g in ipairs(fs) do if f == g then return true end end return false end }
end
local function value_node(v)
  local o, raw = observable(), v
  return setmetatable({}, {
    __index = function(_, k) if k == "value" then return raw end return o[k] end,
    __newindex = function(_, k, x) assert(k == "value"); assert(type(x) == type(raw))
      if x ~= raw then raw = x; for _, f in ipairs(o.fs) do f() end end end })
end

local function cell()
  local t = {}
  local limits = { note_value = 121, instrument_value = 255, volume_value = 255, delay_value = 255, effect_amount_value = 255 }
  t.clear = function() t.note_value=121 t.instrument_value=255 t.volume_value=255 t.delay_value=0
    t.effect_number_string="00" t.effect_amount_value=0 end
  t.clear()
  return strict("NoteColumn", t, function(k, v)
    if limits[k] then assert(math.type(v) == "integer" and v >= 0 and v <= limits[k], k .. "=" .. tostring(v)) end end)
end
local LINES = 64
local grid = {}
for t = 1, 3 do grid[t] = {} for l = 1, LINES do grid[t][l] = { cell(), cell() } end end
local tracks = {}
for t = 1, 3 do tracks[t] = strict("Track", { name = "T"..t, type = t == 3 and 2 or 1, visible_note_columns = 2,
  volume_column_visible = false, delay_column_visible = false, sample_effects_column_visible = false }) end
local pattern = { number_of_lines = LINES, track = function(_, t) return { line = function(_, l)
  assert(l >= 1 and l <= LINES, "linea fuori pattern"); return { note_column = function(_, c) return assert(grid[t][l][c]) end } end } end }
local song = { selected_track_index = 1, selected_note_column_index = 1, selected_instrument_index = 3,
  selected_pattern = pattern, selection_in_pattern = nil, transport = { lpb = 4, tpl = 12 },
  track = function(_, t) return tracks[t] end, describe_batch_undo = function() end }

local views, bad = {}, {}
local allowed = {}
for w in ("text width height font tooltip min max value bind notifier default items margin spacing style mode render midi_mapping visible size id"):gmatch("%S+") do allowed[w] = true end
local ctx_calls = 0
local function make(kind, props)
  local v = { kind = kind, children = {}, tooltip = "", text = "", value = 1 }
  for k, x in pairs(props or {}) do
    if type(k) == "number" then v.children[k] = x
    else assert(allowed[k], kind .. "." .. k); if k ~= "tooltip" then v[k] = x end end end
  if v.bind then
    local b = v.bind.value
    if v.min then assert(b >= v.min and b <= v.max, kind .. " fuori limiti: " .. b) end
    if v.items then assert(v.items[b], "voce menu") end
  end
  v.add_view = function(_, c) v.children[#v.children+1] = assert(c) end
  v.update = function() ctx_calls = ctx_calls + 1
    v.render(setmetatable({ size = { width = 512, height = 96 }, fill_rect = function(_, x, y, w, h)
      assert(x >= 0 and y >= -0.01 and w > 0 and h > 0 and y + h <= 96.01, "disegno fuori area " .. y .. " " .. h) end }, nil)) end
  views[#views+1] = v
  return v
end
local status, idle, menus, midi, keys = "", observable(), {}, {}, {}
local tool = { app_idle_observable = idle, add_menu_entry = function(_, e) menus[e.name] = e.invoke end,
  add_keybinding = function(_, e) keys[e.name] = e.invoke end, add_midi_mapping = function(_, e) midi[e.name] = e.invoke end }
local dlg = { visible = false, show = function() end }
local app = { show_status = function(_, s) status = s end, show_custom_dialog = function() dlg.visible = true return dlg end }
renoise = strict("renoise", {
  song = function() return song end, app = function() return app end, tool = function() return tool end,
  Track = { TRACK_TYPE_SEQUENCER = 1 },
  Document = { create = function() return function(p) local d = {} for k, v in pairs(p) do d[k] = value_node(v) end return d end end },
  ViewBuilder = function() return setmetatable({}, { __index = function(_, kind) return function(_, p) return make(kind, p) end end }) end })
setmetatable(_G, { __index = function(_, k) error("globale non definita: " .. k, 2) end,
  __newindex = function(_, k) error("globale assegnata: " .. k, 2) end })

dofile("src/main.lua")
local prefs = tool.preferences
local function snapshot(t, c) local o = {} for l = 1, LINES do local x = grid[t][l][c]
  o[l] = table.concat({ x.note_value, x.volume_value, x.delay_value, x.effect_number_string, x.effect_amount_value }, ",") end
  return table.concat(o, "|") end
local function button(text) for _, v in ipairs(views) do if v.kind == "button" and v.text == text then return v.notifier end end error("manca " .. text) end
local function tick() for _, f in ipairs({ table.unpack(idle.fs) }) do f() end end
local empty = snapshot(1, 2)

midi["Generatore di pattern:Genera"]({ is_trigger = function() return true end }) -- a finestra chiusa
check(snapshot(1, 1) ~= empty, "genera senza finestra")
menus["Main Menu:Tools:Generatore di pattern..."]()
button("Genera")()
local s0 = snapshot(1, 1)
check(snapshot(1, 2) == empty and snapshot(2, 1) == empty, "tocca solo una colonna")
for l = 1, LINES do local x = grid[1][l][1]; if x.note_value < 120 then check(x.instrument_value == 2, "strumento") end end

for _ = 1, 5 do local b = snapshot(1, 1); button("Muta")(); check(snapshot(1, 1) ~= b, "la mutazione si sente") end
for _ = 1, 5 do button("Indietro")() end
check(snapshot(1, 1) == s0, "indietro torna all'inizio"); button("Indietro")()
button("Nuovo seme")(); check(snapshot(1, 1) ~= s0, "nuovo seme")

local before = snapshot(1, 1)
prefs.pulses.value = 3; tick(); check(snapshot(1, 1) == before, "senza auto non scrive")
prefs.auto_write.value = true; prefs.pulses.value = 5; check(snapshot(1, 1) == before, "attende idle")
tick(); check(snapshot(1, 1) ~= before, "auto scrive")

-- selezione: fuori non cambia nulla
prefs.auto_write.value = false
song.selection_in_pattern = { start_track = 2, end_track = 2, start_line = 17, end_line = 32, start_column = 2, end_column = 2 }
prefs.pulses.value = 16; button("Genera")()
for l = 1, LINES do check((grid[2][l][2].note_value == 121) == (l < 17 or l > 32), "selezione, linea " .. l) end
song.selection_in_pattern.end_track = 3; button("Genera")(); check(status:find("più tracce"), "selezione multipla")
song.selection_in_pattern = nil
-- un clic (selezione di una linea) vale come traccia intera
song.selection_in_pattern = { start_track = 2, end_track = 2, start_line = 5, end_line = 5, start_column = 1, end_column = 1 }
song.selected_track_index = 2; button("Genera")()
check(grid[2][60][1].note_value < 120, "clic = traccia intera")
local drawn = ctx_calls; tick(); check(ctx_calls > drawn, "anteprima segue il cursore")
drawn = ctx_calls; tick(); check(ctx_calls == drawn, "niente ridisegni inutili")
song.selection_in_pattern = nil
song.selected_track_index = 3; button("Genera")(); check(status:find("Master"), "master rifiutato"); button("Muta")()
song.selected_track_index = 1; song.selected_note_column_index = 0; button("Genera")()

for _, v in ipairs(views) do if v.kind == "popup" and v.items[2] == "Cassa" then
  for i = 1, #v.items do v.notifier(i); button("Genera")(); button("Muta")() 
    for _, w in ipairs(views) do if w.bind and w.min then local b = w.bind.value; check(b >= w.min and b <= w.max, "preset nei limiti") end end
  end end end
dlg.visible = false; tick(); check(#idle.fs == 0, "idle rilasciato")
menus["Pattern Editor:Generatore di pattern..."](); check(#idle.fs == 1, "riapertura")
check(ctx_calls > 10, "anteprima disegnata")
print("tool: superato")

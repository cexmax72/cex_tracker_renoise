-- Ponte Claude: server TCP locale. Una richiesta JSON per riga,
-- {"command": "...", "args": {...}}, una risposta JSON per riga.

local json = require "json"
local commands = require "commands"

-- Solo questo computer: mai un indirizzo raggiungibile dalla rete.
local ADDRESS, PORT = "127.0.0.1", 47855
local MAX_REQUEST = 4 * 1024 * 1024

local prefs = renoise.Document.create("PonteClaudePreferences") { enabled = true }
renoise.tool().preferences = prefs

local server
local buffers = {}  -- dati parziali per connessione; false = connessione rifiutata

local function status(message) renoise.app():show_status("Ponte Claude: " .. message) end

local function answer(line)
  local parsed, request = pcall(json.decode, line)
  if not parsed or type(request) ~= "table" then
    return { ok = false, error = parsed and "richiesta non valida" or request }
  end
  local command = type(request.command) == "string" and commands[request.command]
  if not command then
    return { ok = false, error = "comando sconosciuto: " .. tostring(request.command) }
  end
  local ok, result = pcall(command, type(request.args) == "table" and request.args or {})
  if not ok then return { ok = false, error = tostring(result) } end
  return { ok = true, result = result }
end

local function key_of(client) return client.peer_address .. ":" .. client.peer_port end

local function receive(client, data)
  local key = key_of(client)
  if buffers[key] == false then return end
  local buffer = (buffers[key] or "") .. data
  -- Le nostre richieste iniziano sempre con "{". Altro (per esempio una pagina
  -- web che prova una richiesta HTTP) viene ignorato. Non si chiude la connessione
  -- da qui: farlo dentro il callback blocca il server socket di Renoise.
  if buffer:sub(1, 1) ~= "{" or #buffer > MAX_REQUEST then
    buffers[key] = false
    return
  end
  -- le richieste arrivano una alla volta, ma TCP le puo' spezzare o unire
  local from = 1
  while true do
    local stop = buffer:find("\n", from, true)
    if not stop then break end
    client:send(json.encode(answer(buffer:sub(from, stop - 1))) .. "\n")
    from = stop + 1
  end
  buffers[key] = from <= #buffer and buffer:sub(from) or nil
end

-- una porta riusata non eredita lo stato della connessione precedente
local function accept(client) buffers[key_of(client)] = nil end

local function stop()
  if server then
    if server.is_running then server:stop() end
    if server.is_open then server:close() end
  end
  server, buffers = nil, {}
end

local function start()
  stop()
  local problem
  server, problem = renoise.Socket.create_server(ADDRESS, PORT, renoise.Socket.PROTOCOL_TCP)
  if not server then return status("non attivo, " .. tostring(problem)) end
  server:run {
    socket_error = function(message) print("Ponte Claude: " .. tostring(message)) end,
    socket_accepted = accept,
    socket_message = receive,
  }
  status("attivo")
end

local function toggle()
  prefs.enabled.value = not prefs.enabled.value
  if prefs.enabled.value then start() else
    stop()
    status("disattivato")
  end
end

renoise.tool():add_menu_entry {
  name = "Main Menu:Tools:Ponte Claude attivo",
  invoke = toggle,
  selected = function() return server ~= nil end,
}

renoise.tool().tool_finished_loading_observable:add_notifier(function()
  if prefs.enabled.value then start() end
end)
renoise.tool().tool_will_unload_observable:add_notifier(stop)

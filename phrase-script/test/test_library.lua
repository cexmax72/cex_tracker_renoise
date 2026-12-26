-- Ogni script in catalogo esiste, compila e ha titolo e descrizione; ogni file e'
-- in catalogo. Le note prodotte si controllano solo dentro Renoise.
local source = assert(io.open("src/main.lua", "rb")):read("*a")
local catalog = source:match("local CATALOG = (%b{})")
local count, seen = 0, {}
for name in catalog:gmatch('"([%l%-]+)"') do
  local file = assert(io.open("src/script/" .. name .. ".lua", "rb"), "manca " .. name)
  local text = file:read("*a"):gsub("\r", "")
  file:close()
  local header = assert(text:match("^%-%-%[%[\n(.-)%-%-%]%]"), name .. ": commento iniziale assente")
  assert(header:match("^%s*(.-)\n(.*)$"), name .. ": descrizione assente")
  assert(load(text, name))
  assert(not seen[name], name .. " ripetuto")
  seen[name], count = true, count + 1
end
local listing = io.popen('dir /b "src\\script"')
for file in listing:lines() do
  local name = file:match("^(.-)%.lua")
  assert(name and seen[name], file .. " non e' in catalogo")
end
listing:close()
assert(count == 14)
print("libreria di phrase: " .. count .. " script a posto")

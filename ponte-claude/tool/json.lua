-- JSON minimo. I null diventano nil; una tabella vuota si codifica come {}
-- salvo che sia marcata con json.array().

local json = {}
local array_mark = {}

function json.array(t) return setmetatable(t or {}, array_mark) end

local escapes = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function quote(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    return escapes[c] or ("\\u%04x"):format(c:byte())
  end) .. '"'
end

function json.encode(v)
  local kind = type(v)
  if kind == "string" then return quote(v) end
  if kind == "boolean" then return tostring(v) end
  if kind == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    if v % 1 == 0 and math.abs(v) < 1e15 then return ("%d"):format(v) end
    return ("%.6g"):format(v)
  end
  if kind == "table" then
    local out = {}
    if getmetatable(v) == array_mark or #v > 0 then
      for i = 1, #v do out[i] = json.encode(v[i]) end
      return "[" .. table.concat(out, ",") .. "]"
    end
    for k, x in pairs(v) do out[#out + 1] = quote(tostring(k)) .. ":" .. json.encode(x) end
    return "{" .. table.concat(out, ",") .. "}"
  end
  return "null"
end

local function utf8_char(code)
  local char, floor = string.char, math.floor
  if code < 0x80 then return char(code) end
  if code < 0x800 then return char(0xC0 + floor(code / 64), 0x80 + code % 64) end
  if code < 0x10000 then
    return char(0xE0 + floor(code / 4096), 0x80 + floor(code / 64) % 64, 0x80 + code % 64)
  end
  return char(0xF0 + floor(code / 262144), 0x80 + floor(code / 4096) % 64,
    0x80 + floor(code / 64) % 64, 0x80 + code % 64)
end

local unescapes = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

function json.decode(s)
  local pos = 1
  local value

  local function fail(what) error("JSON non valido, carattere " .. pos .. ": " .. what, 0) end
  local function skip() pos = s:find("%S", pos) or #s + 1 end

  local function string_value()
    local out = {}
    pos = pos + 1
    while true do
      local stop = s:find('["\\]', pos) or fail("stringa non chiusa")
      out[#out + 1] = s:sub(pos, stop - 1)
      if s:sub(stop, stop) == '"' then
        pos = stop + 1
        return table.concat(out)
      end
      local c = s:sub(stop + 1, stop + 1)
      pos = stop + 2
      if c == "u" then
        local code = tonumber(s:match("^%x%x%x%x", pos) or fail("\\u"), 16)
        pos = pos + 4
        local low = s:match("^\\u([dD][c-fC-F]%x%x)", pos)
        if code >= 0xD800 and code < 0xDC00 and low then
          code = 0x10000 + (code - 0xD800) * 1024 + tonumber(low, 16) - 0xDC00
          pos = pos + 6
        end
        out[#out + 1] = utf8_char(code)
      else
        out[#out + 1] = unescapes[c] or c
      end
    end
  end

  local function list_value()
    local out = json.array()
    pos = pos + 1
    skip()
    if s:sub(pos, pos) == "]" then pos = pos + 1 return out end
    local n = 0
    while true do
      n = n + 1
      out[n] = value()
      skip()
      local c = s:sub(pos, pos)
      pos = pos + 1
      if c == "]" then return out end
      if c ~= "," then fail("attesa , o ]") end
    end
  end

  local function object_value()
    local out = {}
    pos = pos + 1
    skip()
    if s:sub(pos, pos) == "}" then pos = pos + 1 return out end
    while true do
      skip()
      if s:sub(pos, pos) ~= '"' then fail("attesa una chiave") end
      local key = string_value()
      skip()
      if s:sub(pos, pos) ~= ":" then fail("attesi :") end
      pos = pos + 1
      out[key] = value()
      skip()
      local c = s:sub(pos, pos)
      pos = pos + 1
      if c == "}" then return out end
      if c ~= "," then fail("attesa , o }") end
    end
  end

  value = function()
    skip()
    local c = s:sub(pos, pos)
    if c == '"' then return string_value() end
    if c == "{" then return object_value() end
    if c == "[" then return list_value() end
    for word, v in pairs { ["true"] = true, ["false"] = false } do
      if s:sub(pos, pos + #word - 1) == word then pos = pos + #word return v end
    end
    if s:sub(pos, pos + 3) == "null" then pos = pos + 4 return nil end
    local number = s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
    if not (number and tonumber(number)) then fail("valore sconosciuto") end
    pos = pos + #number
    return tonumber(number)
  end

  local result = value()
  skip()
  if pos <= #s then fail("testo in eccesso") end
  return result
end

return json

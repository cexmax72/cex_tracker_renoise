local json = require "json"
local function check(ok, what) if not ok then error("FALLITO: " .. what, 2) end end
check(json.encode({ a = 1.5 }) == '{"a":1.5}', "oggetto")
check(json.encode(json.array()) == "[]" and json.encode({}) == "{}", "vuoti")
check(json.encode({ 1, "x\n\"\\", true }) == '[1,"x\\n\\"\\\\",true]', "lista")
check(json.encode(3.0) == "3" and json.encode(0 / 0) == "null", "numeri")
local v = json.decode(' {"n":[1,-2.5e2,null,{"k":false}],"s":"\\u00e8 \\ud83c\\udfb5 \\/","v":{}} ')
check(v.n[1] == 1 and v.n[2] == -250 and v.n[4].k == false, "decodifica")
check(v.s == "è 🎵 /", "unicode")
for _, bad in ipairs { "", "{", '{"a"}', "[1,]", "[1 2]", '"x', "{}x", "nul", "-" } do
  check(not pcall(json.decode, bad), "deve rifiutare " .. bad)
end
print("json: superato")

#!/bin/sh
# Test senza Renoise aperto. Usa il Lua incluso in Renoise e Node.
LUA="/c/Program Files/Renoise 3.5.5/Resources/3rdParty/LuaLS/bin/lua-language-server-win_x64.exe"
root="$(cd "$(dirname "$0")" && pwd)"
run_lua() {
  cd "$root/$1" || exit 1
  "$LUA" -e "package.path='$2/?.lua;'..package.path; local ok,e=xpcall(dofile,debug.traceback,'test/$3.lua'); if not ok then print(e) os.exit(1) end os.exit(0)" </dev/null || exit 1
}
run_lua generatore-pattern src test_engine
run_lua generatore-pattern src test_tool
run_lua ponte-claude tool test_json
run_lua phrase-script src test_library
cd "$root/ponte-claude" && node --test test/test_mcp.mjs

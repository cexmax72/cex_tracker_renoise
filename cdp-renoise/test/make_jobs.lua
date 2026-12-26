-- Prepara una cartella per ogni combinazione processo / valori / sorgente.
-- Uso: make_jobs(cartella di lavoro, cartella CDP); vedi run_cdp.mjs
local processes = require "processes"
local root, folder = JOB_ROOT, CDP_FOLDER
local sources = {
  { "mono16", 1, 44100, 0.5 }, { "stereo24", 2, 48000, 1.2 }, { "stereo32f", 2, 44100, 0.12 },
}
local index = assert(io.open(root .. "/jobs.txt", "wb"))
for n, process in ipairs(processes.list) do
  for _, s in ipairs(sources) do
    for _, kind in ipairs { "min", "default", "max" } do
      local p = {}
      for _, param in ipairs(process.params) do p[param.name] = param[kind] end
      local info = { channels = s[2], rate = s[3], frames = math.floor(s[3] * s[4]), duration = s[4] }
      local expected = processes.output_seconds(process, processes.clean(process, p), info)
      if expected <= 60 then
        local name = ("%02d_%s_%s"):format(n, s[1], kind)
        index:write(table.concat({ name, s[1], expected, process.name }, "\t"), "\n")
        local f = assert(io.open(root .. "/" .. name .. ".cmd", "wb"))
        f:write(processes.script(process, p, info, folder, true))
        f:close()
      end
    end
  end
end
index:close()

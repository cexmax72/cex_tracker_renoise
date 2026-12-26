--[[
  Hi-hat vivo
  Sedicesimi con accenti, swing e rullate improvvise.

  Una rullata nasce restituendo dal 'pulse' una tabella al posto di un numero:
  { 1, 1, 1 } infila tre colpi nel tempo di uno.
--]]

local ACCENTI = { 1.0, 0.45, 0.7, 0.5 }

return pattern {
  unit = "1/16",
  parameter = {
    parameter.number("swing", 0.15, { 0, 0.6 }, "Swing", "Ritardo dei sedicesimi pari"),
    parameter.number("rullate", 0.08, { 0, 1 }, "Rullate"),
    parameter.integer("divisione", 3, { 2, 6 }, "Divisione", "Colpi massimi in una rullata"),
    parameter.number("vuoti", 0.05, { 0, 1 }, "Vuoti"),
  },
  pulse = function(context)
    local p = context.parameter
    if math.random() < p.vuoti then
      return 0
    elseif math.random() < p.rullate then
      local colpi = {}
      for i = 1, math.random(2, p.divisione) do colpi[i] = 1 end
      return colpi
    end
    return 1
  end,
  event = function(context)
    local p = context.parameter
    -- pulse_time è 1 per un passo intero, 1/3 dentro una rullata di tre
    if context.pulse_time < 1 then
      return { key = "c4", volume = math.random(35, 75) / 100 }
    end
    -- pulse_time_step conta il tempo in passi, anche dopo una rullata
    local passo = math.floor(context.pulse_time_step + 0.001) + 1
    return {
      key = "c4",
      volume = ACCENTI[math.imod(passo, #ACCENTI)] * math.random(85, 100) / 100,
      delay = passo % 2 == 0 and p.swing or 0,
    }
  end,
}

-- DA PROVARE: Rullate 0.4 e Divisione 6 per un hi-hat trap o IDM.
-- DA PROVARE: ACCENTI = { 0.4, 0.5, 1.0, 0.5 } per l'accento in levare.

--[[
  Basso acido
  Linee da 16 passi alla TB-303: fondamentale insistente, ottave, accenti, pause.

  Ogni Seme è una linea diversa e sempre uguale a se stessa: girali finché ne
  trovi una, poi annota il numero. Per lo scivolato imposta lo strumento su
  monofonico con glide.
--]]

local function crea_linea(seme, densita, movimento)
  local caso = math.randomstate(seme)
  local linea = {}
  for passo = 1, 16 do
    -- si estraggono sempre tutti i numeri, così Densità e Movimento
    -- cambiano la linea senza stravolgerla
    local suona, muove, grado, ottava, accento = caso(), caso(), caso(2, 7), caso(), caso()
    linea[passo] = {
      suona = passo == 1 or suona < densita,
      grado = (passo > 1 and muove < movimento) and grado or 1,
      ottava = (ottava < 0.12 and 12) or (ottava > 0.92 and -12) or 0,
      accento = accento < 0.3,
    }
  end
  return linea
end

return pattern {
  unit = "1/16",
  parameter = {
    parameter.integer("seme", 303, { 1, 999 }, "Seme"),
    parameter.number("densita", 0.75, { 0.1, 1 }, "Densità"),
    parameter.number("movimento", 0.4, { 0, 1 }, "Movimento", "Quanto ci si allontana dalla fondamentale"),
    parameter.enum("scala", "phrygian", { "phrygian", "minor", "pentatonic minor", "dorian",
      "phrygian dominant" }, "Scala"),
  },
  event = function(context)
    local p = context.parameter
    local linea = crea_linea(p.seme, p.densita, p.movimento)
    local passo = linea[math.imod(context.step, #linea)]
    if not passo.suona then return "off" end
    local note = scale("c3", p.scala).notes
    return {
      key = note[math.imod(passo.grado, #note)] + passo.ottava,
      volume = passo.accento and 1.0 or 0.6,
    }
  end,
}

-- DA PROVARE: collega il volume al taglio del filtro: gli accenti "aprono" il suono.
-- DA PROVARE: Movimento 0 per una sola nota con le ottave.

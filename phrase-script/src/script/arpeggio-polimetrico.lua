--[[
  Arpeggio polimetrico
  Note, accenti e ottave girano su tre cicli di lunghezza diversa.

  Con cicli di 5, 3 e 7 passi il disegno completo si ripete solo dopo
  5 x 3 x 7 = 105 passi: poche regole, molto movimento.
--]]

-- Il ciclo delle note usa i primi N gradi di questo giro (0 = fondamentale)
local GRADI = { 1, 3, 5, 7, 4, 2, 6, 5, 3 }

return pattern {
  unit = "1/16",
  parameter = {
    parameter.enum("scala", "minor", { "minor", "dorian", "phrygian", "major", "lydian",
      "harmonic minor" }, "Scala"),
    parameter.integer("ciclo_note", 5, { 1, 9 }, "Ciclo note"),
    parameter.integer("ciclo_accenti", 3, { 1, 9 }, "Ciclo accenti"),
    parameter.integer("ciclo_ottave", 7, { 1, 9 }, "Ciclo ottave",
      "Un salto d'ottava ogni N passi"),
  },
  event = function(context)
    local p = context.parameter
    local passo = context.step
    local note = scale("c4", p.scala).notes
    local key = note[GRADI[math.imod(passo, p.ciclo_note)]]
    -- math.imod torna 1 all'inizio di ogni ciclo
    if math.imod(passo, p.ciclo_ottave) == p.ciclo_ottave then key = key + 12 end
    local volume = math.imod(passo, p.ciclo_accenti) == 1 and 1.0 or 0.5
    return { key = key, volume = volume }
  end,
}

-- DA PROVARE: cicli uguali (4, 4, 4) per sentire cosa toglie il polimetro.
-- DA PROVARE: assegna un ciclo a un'automazione e spostalo durante il brano.

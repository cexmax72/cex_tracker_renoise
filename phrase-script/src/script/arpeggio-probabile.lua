--[[
  Arpeggio probabile
  Un giro di otto note in cui ogni passo può suonare, tacere o saltare d'ottava.

  I primi passi di ogni gruppo di quattro suonano più spesso: il ritmo resta
  riconoscibile anche con molta casualità.
--]]

local GIRO = { 1, 5, 3, 7, 5, 3, 4, 2 } -- gradi della scala
local PESI = { 1.0, 0.5, 0.8, 0.6 }     -- importanza dei quattro sedicesimi

return pattern {
  unit = "1/16",
  parameter = {
    parameter.enum("scala", "minor", { "minor", "dorian", "phrygian", "major", "lydian",
      "harmonic minor" }, "Scala"),
    parameter.number("densita", 0.75, { 0, 1 }, "Densità"),
    parameter.number("salti", 0.2, { 0, 1 }, "Salti d'ottava"),
    parameter.boolean("stacca", true, "Stacca", "I passi vuoti fermano la nota"),
  },
  event = function(context)
    local p = context.parameter
    local peso = PESI[math.imod(context.step, #PESI)]
    -- a densità 1 suona tutto, a 0 niente; in mezzo contano i pesi
    if math.random() >= p.densita ^ (1 / (peso * peso)) then
      return p.stacca and "off" or nil
    end
    local note = scale("c4", p.scala).notes
    local key = note[GIRO[math.imod(context.step, #GIRO)]]
    if math.random() < p.salti then
      key = key + (math.random() < 0.7 and 12 or -12)
    end
    return { key = key, volume = 0.4 + 0.6 * peso * math.random(80, 100) / 100 }
  end,
}

-- DA PROVARE: Densità 0.4 su un suono con molto riverbero o delay.
-- DA PROVARE: cambia GIRO: { 1, 1, 5, 1, 7, 1, 5, 3 } insiste sulla fondamentale.

--[[
  Fasi
  Due voci suonano lo stesso giro; la seconda slitta di un passo ogni tanto.

  È l'idea di Steve Reich in Piano Phase: dal canone nascono melodie che
  nessuna delle due voci sta suonando.
--]]

-- Gradi della scala: il giro da sovrapporre a se stesso
local GIRO = { 1, 2, 5, 6, 7, 2, 1, 6, 5, 2, 7, 6 }

return pattern {
  unit = "1/16",
  parameter = {
    parameter.integer("giri", 4, { 1, 16 }, "Giri", "Ripetizioni prima di ogni slittamento"),
    parameter.integer("lunghezza", 12, { 2, 12 }, "Lunghezza"),
    parameter.integer("intervallo", 0, { -12, 12 }, "Seconda voce", "Trasposizione in semitoni"),
    parameter.number("larghezza", 0.6, { 0, 1 }, "Larghezza", "Quanto separare le voci a sinistra e destra"),
    parameter.enum("scala", "dorian", { "dorian", "minor", "major", "lydian", "phrygian" }, "Scala"),
  },
  event = function(context)
    local p = context.parameter
    local note = scale("c4", p.scala).notes
    local passo = context.step - 1
    local slittamento = math.floor(passo / (p.lunghezza * p.giri))
    local function nota(posizione)
      return note[GIRO[posizione % p.lunghezza + 1]]
    end
    return {
      { key = nota(passo), volume = 0.8, panning = -p.larghezza },
      { key = nota(passo + slittamento) + p.intervallo, volume = 0.8, panning = p.larghezza },
    }
  end,
}

-- DA PROVARE: Giri 1 per uno slittamento continuo.
-- DA PROVARE: Seconda voce 12 o 7 su un suono percussivo e breve (marimba).

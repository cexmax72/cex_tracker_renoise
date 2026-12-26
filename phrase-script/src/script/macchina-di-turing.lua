--[[
  Macchina di Turing
  Una melodia ad anello che muta lentamente, come il modulo di Tom Whitwell.

  Mutazione 0 = anello bloccato, 1 = sempre nuova. Il bello sta fra 0.02 e 0.2:
  alza finché esce qualcosa di buono, poi riporta a 0 per tenerlo.
--]]

return pattern {
  unit = "1/16",
  parameter = {
    parameter.number("mutazione", 0.05, { 0, 1 }, "Mutazione"),
    parameter.integer("lunghezza", 8, { 2, 16 }, "Lunghezza"),
    parameter.integer("estensione", 10, { 1, 21 }, "Estensione", "Gradi della scala disponibili"),
    parameter.number("pause", 0.25, { 0, 0.9 }, "Pause"),
    parameter.enum("scala", "minor", { "minor", "dorian", "phrygian", "pentatonic minor",
      "major", "lydian", "whole tone" }, "Scala"),
    parameter.integer("seme", 1, { 1, 999 }, "Seme", "Punto di partenza: vale dalla prossima nota premuta"),
  },
  event = function(init_context)
    -- randomstate: stesso seme, stessa melodia a ogni avvio
    local caso = math.randomstate(init_context.parameter.seme)
    -- 16 caselle con due numeri tra 0 e 1: altezza e "presenza"
    local anello = {}
    for i = 1, 16 do anello[i] = { altezza = caso(), presenza = caso() } end
    return function(context)
      local p = context.parameter
      local casella = anello[math.imod(context.step, p.lunghezza)]
      if caso() < p.mutazione then
        casella.altezza, casella.presenza = caso(), caso()
      end
      if casella.presenza < p.pause then return "off" end
      -- l'altezza diventa un grado, poi una nota nell'ottava giusta
      local note = scale("c4", p.scala).notes
      local grado = math.floor(casella.altezza * p.estensione)
      return {
        key = note[grado % #note + 1] + 12 * math.floor(grado / #note),
        volume = 0.5 + 0.5 * casella.presenza,
      }
    end
  end,
}

-- DA PROVARE: due phrase con lo stesso seme e lunghezze 8 e 7.
-- DA PROVARE: Estensione 3 per un ostinato, 21 per linee molto ampie.

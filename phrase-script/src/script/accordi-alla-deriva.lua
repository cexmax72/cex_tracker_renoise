--[[
  Accordi alla deriva
  Accordi lenti che cambiano una o due note alla volta, per pad e drone.

  Ogni voce si sposta al massimo di un grado: gli accordi restano legati fra
  loro anche se nessuno li ha scritti.
--]]

return pattern {
  unit = "beats",
  parameter = {
    parameter.integer("durata", 4, { 1, 16 }, "Durata", "Battiti per accordo"),
    parameter.integer("voci", 4, { 2, 6 }, "Voci"),
    parameter.number("deriva", 0.4, { 0, 1 }, "Deriva", "Probabilità che una voce si muova"),
    parameter.number("strappo", 0.15, { 0, 0.9 }, "Arpeggiato", "Ritardo tra la prima e l'ultima voce"),
    parameter.enum("scala", "dorian", { "dorian", "minor", "lydian", "major", "phrygian",
      "pentatonic minor" }, "Scala"),
  },
  pulse = function(context)
    return (context.pulse_step - 1) % context.parameter.durata == 0
  end,
  event = function(init_context)
    local gradi = { 0, 4, 8, 9, 11, 13 } -- posizioni di partenza nella scala
    return function(context)
      local p = context.parameter
      local note = scale("c3", p.scala).notes
      local accordo = {}
      for voce = 1, p.voci do
        if context.step > 1 and math.random() < p.deriva then
          local nuovo = gradi[voce] + (math.random() < 0.5 and 1 or -1)
          -- le voci non si incrociano e restano in due ottave e mezza
          local sotto = voce > 1 and gradi[voce - 1] or -3
          local sopra = voce < #gradi and gradi[voce + 1] or 18
          if nuovo > sotto and nuovo < sopra then gradi[voce] = nuovo end
        end
        local grado = gradi[voce]
        accordo[voce] = {
          key = note[grado % #note + 1] + 12 * math.floor(grado / #note),
          volume = voce == 1 and 0.8 or 0.55,
          delay = p.strappo * (voce - 1) / (p.voci - 1),
        }
      end
      return accordo
    end
  end,
}

-- DA PROVARE: Durata 16 e Deriva 0.2 su un drone creato con i processi CDP.
-- DA PROVARE: cambia 'gradi' in { 0, 2, 4, 6, 8, 10 } per accordi per terze.

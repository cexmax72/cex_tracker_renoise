--[[
  Mappa logistica
  x = r * x * (1 - x): una moltiplicazione che passa dall'ordine al caos.

  Sposta Caos mentre suona:
    3.2   due note alternate
    3.5   quattro note
    3.57  comincia il caos
    3.83  un'isola di ordine: tre note
    4.0   caos pieno
--]]

return pattern {
  unit = "1/16",
  parameter = {
    parameter.number("caos", 3.7, { 2.8, 4 }, "Caos"),
    parameter.integer("estensione", 12, { 2, 21 }, "Estensione", "Gradi della scala disponibili"),
    parameter.enum("scala", "minor", { "minor", "dorian", "phrygian", "pentatonic minor",
      "major", "lydian", "chromatic" }, "Scala"),
    parameter.number("soglia", 0.0, { 0, 0.9 }, "Soglia", "Sotto questo valore c'è una pausa"),
  },
  event = function(init_context)
    local x = 0.3
    return function(context)
      local p = context.parameter
      x = p.caos * x * (1 - x)
      -- gli errori di arrotondamento possono far cadere l'orbita su 0 o 1
      if not (x > 0.0001 and x < 0.9999) then x = 0.3 end
      if x < p.soglia then return "off" end
      local note = scale("c4", p.scala).notes
      local grado = math.floor(x * p.estensione)
      return {
        key = note[grado % #note + 1] + 12 * math.floor(grado / #note),
        volume = 0.4 + 0.6 * x,
      }
    end
  end,
}

-- DA PROVARE: automatizza Caos da 3.2 a 4 su otto battute.
-- DA PROVARE: usa x anche per il ritardo: delay = x * 0.3

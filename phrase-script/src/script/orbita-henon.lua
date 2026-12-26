--[[
  Orbita di Hénon
  Un attrattore strano a due dimensioni: x sceglie la nota, y il ritmo.

  L'orbita non si ripete mai, ma torna sempre vicino a dove è già passata:
  frasi simili, mai identiche.
--]]

local SCALE = { "minor", "dorian", "phrygian", "pentatonic minor", "major", "whole tone" }

return pattern {
  unit = "1/16",
  parameter = {
    parameter.number("a", 1.4, { 1.0, 1.4 }, "A", "1.4 = attrattore classico, sotto 1.06 cicli brevi"),
    parameter.number("b", 0.3, { 0.1, 0.3 }, "B"),
    parameter.integer("estensione", 14, { 2, 21 }, "Estensione", "Gradi della scala disponibili"),
    parameter.number("densita", 0.7, { 0.1, 1 }, "Densità"),
    parameter.enum("scala", "minor", SCALE, "Scala"),
  },
  event = function(init_context)
    local x, y = 0.1, 0.1
    return function(context)
      local p = context.parameter
      x, y = 1 - p.a * x * x + y, p.b * x
      -- con certi valori l'orbita scappa all'infinito: si riparte
      if not (math.abs(x) < 2) then x, y = 0.1, 0.1 end
      -- da circa [-1.3, 1.3] a [0, 1]
      local alto = math.max(0, math.min(0.999, (x + 1.3) / 2.6))
      local peso = math.max(0, math.min(1, (y / p.b + 1.3) / 2.6))
      -- i passi sul battere suonano comunque
      if context.step % 4 ~= 1 and peso > p.densita then return "off" end
      local note = scale("c4", p.scala).notes
      local grado = math.floor(alto * p.estensione)
      return {
        key = note[grado % #note + 1] + 12 * math.floor(grado / #note),
        volume = 1 - 0.5 * peso,
      }
    end
  end,
}

-- DA PROVARE: A vicino a 1.0 per giri brevi e regolari, poi sali piano.

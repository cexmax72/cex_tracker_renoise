--[[
  Automa cellulare
  Una riga di celle accese e spente genera ritmo e note, battuta dopo battuta.

  A ogni giro ogni cella guarda se stessa e le due vicine e la regola (0-255,
  numerazione di Wolfram) decide se resta accesa. 30 è caotica, 90 disegna
  triangoli, 110 mescola ordine e disordine.
--]]

local function evolvi(celle, regola)
  local nuove = {}
  for i = 1, #celle do
    local sinistra = celle[math.imod(i - 1, #celle)]
    local destra = celle[math.imod(i + 1, #celle)]
    -- le tre celle formano un numero da 0 a 7: quel bit della regola è la risposta
    local bit = sinistra * 4 + celle[i] * 2 + destra
    nuove[i] = math.floor(regola / 2 ^ bit) % 2
  end
  return nuove
end

return pattern {
  unit = "1/16",
  parameter = {
    parameter.integer("regola", 30, { 0, 255 }, "Regola"),
    parameter.integer("celle", 16, { 4, 32 }, "Celle", "Lunghezza del giro: vale dalla prossima nota premuta"),
    parameter.integer("giri", 2, { 1, 8 }, "Giri", "Ripetizioni prima di evolvere"),
    parameter.enum("scala", "pentatonic minor", { "pentatonic minor", "minor", "dorian",
      "whole tone", "chromatic" }, "Scala"),
    parameter.boolean("melodia", true, "Melodia", "Spento: una nota sola, solo ritmo"),
  },
  event = function(init_context)
    local celle = {}
    local function semina()
      for i = 1, init_context.parameter.celle do celle[i] = 0 end
      celle[math.floor(#celle / 2) + 1] = 1 -- una sola cella accesa al centro
      celle[1] = 1
      -- le prime righe sono quasi vuote: si parte dalla quarta
      for _ = 1, 3 do celle = evolvi(celle, init_context.parameter.regola) end
    end
    semina()
    return function(context)
      local p = context.parameter
      local passo = context.step - 1
      if passo > 0 and passo % (#celle * p.giri) == 0 then
        celle = evolvi(celle, p.regola)
        -- alcune regole si spengono: si riaccende una cella
        local accese = 0
        for _, cella in ipairs(celle) do accese = accese + cella end
        if accese == 0 then celle[1] = 1 end
      end
      local i = passo % #celle + 1
      if celle[i] == 0 then return nil end
      local key = 48
      if p.melodia then
        -- quante vicine accese: più affollamento, nota più acuta
        local vicine = 0
        for d = 1, 4 do vicine = vicine + celle[math.imod(i + d, #celle)] end
        local note = scale("c4", p.scala).notes
        key = note[math.imod(vicine + 1, #note)] + (vicine >= #note and 12 or 0)
      end
      return { key = key, volume = i % 4 == 1 and 1.0 or 0.65 }
    end
  end,
}

-- DA PROVARE: regole 18, 22, 45, 73, 105, 150.
-- DA PROVARE: Celle 13 per un ciclo che scorre contro il 4/4.

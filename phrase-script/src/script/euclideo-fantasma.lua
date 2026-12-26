--[[
  Euclideo con note fantasma
  Colpi distribuiti in modo uniforme, con colpi deboli nei vuoti.

  3 colpi su 8 = tresillo, 5 su 8 = cinquillo, 7 su 16 = samba.
--]]

return pattern {
  unit = "1/16",
  parameter = {
    parameter.integer("colpi", 5, { 1, 32 }, "Colpi"),
    parameter.integer("passi", 16, { 1, 32 }, "Passi"),
    parameter.integer("rotazione", 0, { 0, 31 }, "Rotazione"),
    parameter.number("fantasma", 0.25, { 0, 1 }, "Fantasma", "Probabilità nei passi vuoti"),
  },
  event = function(context)
    local p = context.parameter
    local ritmo = pulse.euclidean(math.min(p.colpi, p.passi), p.passi, p.rotazione)
    if ritmo[math.imod(context.step, #ritmo)] == 1 then
      return { key = "c4", volume = 1.0 }
    elseif math.random() < p.fantasma then
      return { key = "c4", volume = math.random(15, 35) / 100 }
    end
    -- senza valore di ritorno il passo resta vuoto
  end,
}

-- DA PROVARE: due phrase uguali su strumenti diversi con 16 e 15 passi.
-- DA PROVARE: key = "c4" -> key = 48 + math.random(0, 2) per scegliere tra tre campioni.

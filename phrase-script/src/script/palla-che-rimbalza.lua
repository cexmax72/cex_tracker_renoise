--[[
  Palla che rimbalza
  Colpi sempre più fitti e più deboli, poi si ricomincia.

  Il 'pulse' gira molto veloce (64 volte per quarto) e lascia passare solo gli
  istanti in cui la palla tocca terra.
--]]

return pattern {
  unit = "1/64",
  resolution = 1 / 4,
  parameter = {
    parameter.number("caduta", 1.0, { 0.25, 4 }, "Primo rimbalzo", "In quarti"),
    parameter.number("elasticita", 0.8, { 0.4, 0.95 }, "Elasticità"),
    parameter.number("pausa", 1.0, { 0, 8 }, "Pausa", "In quarti, prima di ripartire"),
    parameter.integer("altezza", 0, { -12, 12 }, "Salita", "Semitoni aggiunti a ogni giro completo"),
  },
  pulse = function(init_context)
    -- 'attesa' = scatti che mancano al prossimo colpo
    local attesa, distanza, volume = 1, nil, 1
    return function(context)
      local p = context.parameter
      attesa = attesa - 1
      if attesa > 0 then return 0 end
      if distanza == nil then
        distanza, volume = p.caduta * 64, 1 -- nuova caduta
      end
      local questo = volume
      attesa = attesa + distanza
      distanza = distanza * p.elasticita
      volume = volume * (0.5 + p.elasticita / 2)
      if distanza < 2 or volume < 0.05 then
        distanza = nil
        attesa = attesa + p.pausa * 64
      end
      return questo -- il valore diventa il volume, vedi 'event'
    end
  end,
  event = function(init_context)
    local progresso = 0
    return function(context)
      if context.pulse_value >= 1 then progresso = 0 else progresso = progresso + 1 end
      -- la salita si distribuisce sui primi 12 rimbalzi
      local semitoni = context.parameter.altezza * math.min(1, progresso / 12)
      return { key = 48 + math.floor(semitoni + 0.5), volume = context.pulse_value }
    end
  end,
}

-- DA PROVARE: Elasticità 0.95 su un clic breve: la coda diventa quasi una nota.
-- DA PROVARE: Salita 12 su un suono intonato.

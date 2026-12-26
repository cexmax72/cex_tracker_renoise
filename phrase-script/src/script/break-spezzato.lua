--[[
  Break spezzato
  Cassa, rullante e charleston di un break, con tagli e ripetizioni.

  Serve un kit con i tre suoni su tasti diversi. Con il tasto C-4 la cassa è
  su C-4, il rullante e il charleston N semitoni sopra (vedi i parametri).
--]]

-- 16 sedicesimi: K cassa, S rullante, s rullante debole, h charleston, . vuoto
local BREAK = {
  "K.K.SshsK.KKShh.",  -- riscrivi queste righe per cambiare groove
  "K.hKS.hs.sKhS.h.",
  "KhK.S.KsKhs.S.KS",
}

return pattern {
  unit = "1/16",
  parameter = {
    parameter.integer("groove", 1, { 1, 3 }, "Groove"),
    parameter.number("tagli", 0.25, { 0, 1 }, "Tagli", "Probabilità di saltare altrove a ogni quarto"),
    parameter.number("ripeti", 0.1, { 0, 1 }, "Ripeti", "Probabilità di balbettare un colpo"),
    parameter.integer("rullante", 1, { 0, 24 }, "Tasto rullante"),
    parameter.integer("charleston", 2, { 0, 24 }, "Tasto charleston"),
  },
  event = function(init_context)
    -- stato: ricomincia ogni volta che la phrase riparte
    local salto, fermo = 0, nil
    return function(context)
      local p = context.parameter
      local passo = context.step - 1
      if passo % 4 == 0 then
        -- ogni quarto legge il break da un altro punto, sempre a tempo
        salto = math.random() < p.tagli and math.random(0, 3) * 4 or 0
        fermo = nil
      end
      if fermo == nil and math.random() < p.ripeti then fermo = passo + salto end
      local colpo = ((fermo or passo + salto) % 16) + 1
      local simbolo = BREAK[p.groove]:sub(colpo, colpo)
      if simbolo == "K" then
        return { key = 48, volume = 1.0 }
      elseif simbolo == "S" then
        return { key = 48 + p.rullante, volume = 0.95 }
      elseif simbolo == "s" then
        return { key = 48 + p.rullante, volume = math.random(20, 35) / 100 }
      elseif simbolo == "h" then
        return { key = 48 + p.charleston, volume = math.random(45, 70) / 100 }
      end
    end
  end,
}

-- DA PROVARE: Tagli 0 per il break pulito, poi alzalo nelle battute di passaggio.
-- DA PROVARE: con un loop affettato in slice, metti i tasti delle slice al posto dei suoni.

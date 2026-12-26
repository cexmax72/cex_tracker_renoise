--[[
  Arpeggio di accordo
  Percorre un accordo su più ottave, nell'ordine che scegli.

  Il tasto che premi è la fondamentale. Tutti i parametri si possono cambiare
  mentre suona: le note vengono ricalcolate a ogni passo.
--]]

-- Semitoni sopra la fondamentale
local ACCORDI = {
  ["maggiore"] = { 0, 4, 7 },
  ["minore"] = { 0, 3, 7 },
  ["settima"] = { 0, 4, 7, 10 },
  ["minore 7"] = { 0, 3, 7, 10 },
  ["maggiore 7"] = { 0, 4, 7, 11 },
  ["minore 9"] = { 0, 3, 7, 10, 14 },
  ["sospeso"] = { 0, 5, 7 },
  ["diminuito"] = { 0, 3, 6, 9 },
}
local NOMI = { "maggiore", "minore", "settima", "minore 7", "maggiore 7", "minore 9",
  "sospeso", "diminuito" }
local ORDINI = { "su", "giù", "su e giù", "convergente", "casuale" }

-- Elenco delle note dalla più grave alla più acuta
local function note_accordo(nome, ottave)
  local note = {}
  for ottava = 0, ottave - 1 do
    for _, intervallo in ipairs(ACCORDI[nome]) do
      note[#note + 1] = 48 + intervallo + 12 * ottava -- 48 = C-4
    end
  end
  table.sort(note)
  return note
end

-- Quale nota suonare al passo indicato (il primo è 1)
local function posizione(ordine, passo, quante)
  if ordine == "giù" then
    return quante - math.imod(passo, quante) + 1
  elseif ordine == "su e giù" then
    -- gli estremi non si ripetono: 1 2 3 4 3 2 | 1 2 3 4 ...
    local p = math.imod(passo, math.max(1, 2 * quante - 2))
    return p <= quante and p or 2 * quante - p
  elseif ordine == "convergente" then
    -- dagli estremi verso il centro: 1, ultima, 2, penultima...
    local p = math.imod(passo, quante)
    return p % 2 == 1 and (p + 1) / 2 or quante - p / 2 + 1
  elseif ordine == "casuale" then
    return math.random(quante)
  end
  return math.imod(passo, quante)
end

return pattern {
  unit = "1/16",
  parameter = {
    parameter.enum("accordo", "minore 7", NOMI, "Accordo"),
    parameter.enum("ordine", "su e giù", ORDINI, "Ordine"),
    parameter.integer("ottave", 2, { 1, 4 }, "Ottave"),
    parameter.integer("accento", 3, { 1, 8 }, "Accento", "Accenta una nota ogni N"),
  },
  event = function(context)
    local p = context.parameter
    local note = note_accordo(p.accordo, p.ottave)
    local accentata = (context.step - 1) % p.accento == 0
    return {
      key = note[posizione(p.ordine, context.step, #note)],
      volume = accentata and 1.0 or 0.6,
    }
  end,
}

-- DA PROVARE: Accento 3 o 5 contro un ritmo in 4: gli accenti si spostano.
-- DA PROVARE: unit = "1/16" con resolution = 2/3 per un arpeggio in terzine.
-- DA PROVARE: aggiungi un accordo tuo alla tabella ACCORDI e il suo nome a NOMI.

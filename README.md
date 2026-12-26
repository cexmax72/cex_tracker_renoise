# Strumenti per Renoise

Tool per Renoise 3.5 (API 6.2), provati su Windows con Renoise 3.5.5.

| Cartella | Cosa contiene |
| --- | --- |
| `generatore-pattern` | Ritmi euclidei, melodie casuali e caotiche, mutazioni |
| `ponte-claude` | Permette a Claude di leggere e modificare il brano aperto |
| `dist` | I pacchetti `.xrnx` pronti da installare |

## Installazione

Trascina i file `.xrnx` della cartella `dist` sulla finestra di Renoise.

- **Generatore di pattern**: menu Tools > Generatore di pattern.
- **Ponte Claude**: parte da solo con Renoise. Si spegne e riaccende da
  Tools > Ponte Claude attivo.

## Collegare Claude

Serve Node.js 20 o più recente. Aprendo Claude Code in questa cartella, il file
`.mcp.json` propone il server `renoise`: basta approvarlo. Per averlo in ogni cartella:

    claude mcp add --scope user renoise -- node PERCORSO/ponte-claude/mcp/server.mjs

Il ponte ascolta solo su `127.0.0.1:47855`, non è raggiungibile dalla rete. Non chiede una
password: qualsiasi programma in esecuzione su questo computer può usarlo mentre è attivo.
Non esegue codice arbitrario, solo i comandi in `ponte-claude/tool/commands.lua`. Ogni
modifica al brano si annulla con Ctrl+Z.

Variabili facoltative: `RENOISE_LIBRARY` aggiunge cartelle alla ricerca di strumenti e
campioni (separate da `;`), `RENOISE_TIMEOUT` è l'attesa massima in millisecondi.

## Sviluppo

- `run-tests.sh` (da Git Bash): test senza Renoise aperto.
- `node ponte-claude/test/live.mjs --brano-vuoto`: prova nel Renoise vero. Modifica il brano
  aperto, usarla solo su uno vuoto.
- `build.ps1`: ricrea i pacchetti in `dist`. Il motore generativo
  (`generatore-pattern/src/engine.lua`) viene incluso in entrambi.

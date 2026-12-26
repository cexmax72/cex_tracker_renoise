# Strumenti per Renoise

Tool per Renoise 3.5 (API 6.2), provati su Windows con Renoise 3.5.5.

| Cartella | Cosa contiene |
| --- | --- |
| `generatore-pattern` | Ritmi euclidei, melodie casuali e caotiche, mutazioni |
| `ponte-claude` | Permette a Claude di leggere e modificare il brano aperto |
| `cdp-renoise` | Elabora i campioni con i programmi CDP: spettro, waveset, tempo |
| `phrase-script` | Arpeggi, ritmi e sequenze generative che suonano dal vivo |
| `dist` | I pacchetti `.xrnx` pronti da installare |

## Installazione

Trascina i file `.xrnx` della cartella `dist` sulla finestra di Renoise.

- **Generatore di pattern**: menu Tools > Generatore di pattern.
- **Ponte Claude**: parte da solo con Renoise. Si spegne e riaccende da
  Tools > Ponte Claude attivo.
- **Processi CDP**: menu Tools > Processi CDP, o tasto destro nell'editor dei campioni.
- **Libreria di phrase**: menu Tools > Libreria di phrase.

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

## Processi CDP

Servono i programmi del [Composers Desktop Project](https://www.composersdesktop.com), da
installare a parte. Il tool li cerca nel PATH; altrimenti si indica la cartella che contiene
`pvoc.exe` con il pulsante *CDP...*. Funziona solo su Windows.

Seleziona un campione, scegli un processo e premi *Elabora*. Il risultato diventa un nuovo
strumento, un altro campione dello stesso strumento oppure sostituisce l'originale. Renoise
resta utilizzabile durante il lavoro: la finestra "CDP" ridotta a icona non va chiusa. Il
suono prodotto può durare al massimo 180 secondi.

I processi sono descritti in `cdp-renoise/src/processes.lua`: per aggiungerne uno basta una
voce nella tabella.

## Libreria di phrase

Quattordici script per le phrase di Renoise 3.5. Scegline uno, aggiungilo allo strumento
selezionato e tieni premuto un tasto: il tasto è la fondamentale. I parametri si trovano
nell'editor delle phrase e si possono cambiare mentre suona. Da lì si può anche trasformare
lo script in un pattern normale e ritoccarlo a mano.

- **Arpeggi**: di accordo, polimetrico, probabile.
- **Ritmi**: euclideo con note fantasma, hi-hat vivo, break spezzato, palla che rimbalza,
  automa cellulare.
- **Sequenze**: macchina di Turing, mappa logistica, orbita di Hénon, basso acido, accordi
  alla deriva, fasi.

Il codice in `phrase-script/src/script` è commentato, con idee "DA PROVARE" in fondo a ogni
file. Per aggiungere uno script, metti il file nella cartella e il nome in `CATALOG`
(`phrase-script/src/main.lua`).

## Sviluppo

- `run-tests.sh` (da Git Bash): test senza Renoise aperto.
- `node cdp-renoise/test/run_cdp.mjs CARTELLA_CDP`: esegue ogni processo con i veri programmi
  CDP, ai valori minimi, predefiniti e massimi.
- `node ponte-claude/test/live.mjs --brano-vuoto`: prova nel Renoise vero. Modifica il brano
  aperto, usarla solo su uno vuoto.
- `build.ps1`: ricrea i pacchetti in `dist`. Il motore generativo
  (`generatore-pattern/src/engine.lua`) viene incluso in entrambi.

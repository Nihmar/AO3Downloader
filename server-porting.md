# Valutazione del porting del server da Python a Rust o Go

## Sintesi

Il porting del server è **fattibile ma di media/alta complessità**: il server
non è un semplice wrapper HTTP, ma contiene un job manager persistente, parsing
HTML di tre siti diversi, conversione EPUB, database SQLite con migrazioni,
cache immagini e un'API usata da web e Android.

La raccomandazione è:

1. **Non riscrivere adesso** solo per prestazioni: il collo di bottiglia reale è
   la rete (spacing 5 s per sorgente, rate limit, download capitolo per
   capitolo), non la CPU Python.
2. Se il porting diventa un obiettivo (binario più piccolo, avvio più rapido,
   memoria inferiore, distribuzione più semplice), **Go è la scelta più
   pragmatica** rispetto a Rust per questo specifico progetto.
3. In ogni caso **non cambiare l'API JSON, lo schema SQLite, il layout dei file
   scaricati e il frontend statico**: così web e Android continuano a funzionare
   senza riscrittura e il server Python resta un'oracle di confronto durante il
   porting.

## Dimensione attuale del progetto

| Componente | Dimensione |
| --- | ---: |
| Python applicativo (`src/ao3downloader/**/*.py`) | ~11.300 righe, 32 file |
| Test Python (`tests/*.py`) | ~4.300 righe, 121 test |
| Frontend web vanilla JS/CSS/HTML | ~8.250 righe |
| Job manager (`jobs.py`) | ~1.655 righe |
| API/routing (`app.py`) | ~1.095 righe, 64 route FastAPI |
| Libreria/filtri (`library/store.py`) | ~964 righe |
| EPUB (`library/epub.py`) | ~900 righe |
| Parser libro AO3 (`ao3/book.py`) | ~743 righe |
| Client/parser FFN | ~2.100 righe complessive |
| Client/parser Wattpad | ~970 righe complessive |
| Database (`db.py`) | ~526 righe, 8 tabelle, schema v2 con migrazioni |
| Dipendenze runtime Python | `fastapi`, `uvicorn`, `curl_cffi`, `beautifulsoup4`, `lxml` |

La build attuale usa PyInstaller (`packaging/build_server.py`) per produrre
eseguibili standalone Linux/Windows; il frontend è incorporato nel binario e non
ha build Node.

## Mappa della complessità

| Area | Difficoltà porting | Note |
| --- | --- | --- |
| API FastAPI + Pydantic (64 route) | Media | Route e JSON sono il contratto di web/mobile; Axum (Rust) o Chi/Echo (Go) coprono bene il caso, ma vanno riprodotti validazione, error mapping HTTP e file serving. |
| Job manager persistente | Alta | 60 funzioni, worker per sorgente, pool locale EPUB, pause/resume/cancel, riordino, ripresa dopo restart, lock per work, bulk collector e chunking. In Rust richiede attenzione a stato condiviso/async/SQLite; in Go è più lineare con goroutine e mutex. |
| SQLite e migrazioni | Media | Schema semplice, ma vanno replicate migrazioni, transazioni, backup DB multisource, `user_version`, ON DELETE/indici e compatibilità con DB esistenti. |
| Client HTTP + rate limiter | Media/Alta | La parte critica è l'impersonazione TLS/HTTP2 (`curl_cffi` con profilo Chrome) usata per compatibilità con i frontend. Go ha `tls-client`/`utls`; Rust ha `rquest`/`reqwest` o binding curl-impersonate. Va verificato contro i siti reali, senza introdurre bypass. |
| Parser AO3 | Alta | `ao3/parsers.py` + `ao3/book.py` gestiscono ricerca, work page, prefazione, capitoli, note/endnote, sanitizzazione XHTML e link interni. Rust (`scraper`/`html5ever`/`lol_html`) o Go (`goquery`/`net/html`) sono adatti, ma la parità di comportamento richiede molti test fixture. |
| Parser FFN e Wattpad | Media | FFN ha ricerca, categoria/catalogo fandom, capitoli e riassemblaggio HTML; Wattpad usa API JSON v3 + `apiv2/storytext` e preserva immagini. Porting più meccanico, ma tante edge case e fixture. |
| Filtri, URL builder/parser | Media | Logica pura, facile da portare, ma ci sono molti campi/alias e test su URL/ricerca; attenzione a compatibilità JSON con i client. |
| EPUB / Niman | Media | Generazione ZIP/XML/immagini e normalizzazione XHTML sono portabili; va mantenuta la parità byte-per-file con il riferimento Niman (esclusi UUID/modified) e la gestione immagini remote/data URI. |
| Ricerca libreria/filtri/facet | Media | Query SQL dinamiche e tag normalizzati; Go/Rust richiedono builder SQL sicuri e test equivalenti. |
| Packaging e release | Bassa/Media | Go: cross-compilazione Linux/Windows molto semplice, binario statico. Rust: ottimo risultato, ma toolchain cross e dipendenze TLS/CDN più delicate. |
| Frontend e mobile | Bassa | Nessun porting: restano invariati se l'API resta compatibile. Il mobile parla solo con il server Python/portato. |
| Test | Media | 121 test Python sono una specifica preziosa; vanno portati o, meglio, usati come test di contratto contro il nuovo server in modalità black-box. |

## Rust vs Go per questo server

| Criterio | Rust (Axum + Tokio + rusqlite/sqlx) | Go (net/http o Chi/Echo + modernc/mattn sqlite) |
| --- | --- | --- |
| Prestazioni CPU/RAM | Eccellenti, footprint minimo | Molto buone, footprint basso |
| Job concorrenti e pause/resume | Potente ma più complesso (Send/Sync, lock async, SQLite bloccante) | Semplice con goroutine, `context`, mutex, code e worker pool |
| Client HTTP/TLS fingerprint | `rquest`/curl-impersonate: possibile, ma API/ecosistema più in movimento | `tls-client`/`utls`: maturo e usato per casi simili; più semplice da integrare |
| Parsing HTML/XML | `html5ever`/`scraper`/`lol_html`: veloci, API più verbose | `golang.org/x/net/html` + `goquery`: molto produttivo |
| SQLite | `rusqlite` affidabile; async richiede wrapper | `modernc.org/sqlite` puro Go (nessun CGO) o `mattn`; semplice |
| Distribuzione | Binario statico eccellente; cross Windows più macchinoso | `GOOS=windows go build` banale; binario statico; release CI più semplice |
| Velocità di sviluppo | Più lenta, borrow checker e generics | Rapida, curva bassa; meno codice cerimoniale |
| Rischio stimato | Medio/alto | Medio |
| Manutenzione futura | Ottima sicurezza/performance, team skill più rara | Semplice da mantenere, ecosistema ampio |

**Verdetto:** Go è più adatto se l'obiettivo è arrivare a un server unico,
leggero e facile da rilasciare mantenendo lo stesso comportamento. Rust è una
scelta ragionevole solo se si vuole massimizzare performance/controllo e si ha
tempo per gestire async, SQLite e TLS fingerprint con più attenzione.

## Stima dell'impegno

Stime indicative per **parità funzionale completa** (API, SQLite/migrazioni,
job manager, 3 sorgenti, EPUB, reader/immagini, settings, bulk, test e release):

| Scenario | Go | Rust |
| --- | ---: | ---: |
| Solo scheletro API + DB + frontend statico | 4–7 giorni | 6–10 giorni |
| API + SQLite + job manager base | 10–16 giorni | 15–25 giorni |
| Aggiunta sorgenti AO3/FFN/Wattpad e parser | 10–16 giorni | 15–25 giorni |
| EPUB/reader/immagini + parità casi limite | 6–10 giorni | 10–16 giorni |
| Test di contratto, CI/release, hardening | 5–10 giorni | 8–14 giorni |
| **Totale indicativo** | **35–59 giorni-uomo** (7–12 settimane) | **54–90 giorni-uomo** (11–18 settimane) |

I numeri assumono uno sviluppatore già esperto nel linguaggio scelto e con
accesso agli stessi fixture/test. Un porting “giorno per giorno” senza parità
completa può essere più rapido, ma rischia regressioni su job recuperati dopo
restart, link endnote, EPUB, filtri e compatibilità mobile.

## Rischi principali e mitigazioni

1. **TLS/anti-bot compatibility**: `curl_cffi` impersona Chrome; un client
   generico Go/Rust può ricevere 403/challenge. Mitigazione: usare librerie di
   impersonazione TLS/HTTP2 mantenute, testare con i mock e con richieste reali
   a bassa frequenza, mantenere rate limiter/backoff e nessun bypass.
2. **Compatibilità API**: mobile e web dipendono da nomi campo e forme JSON
   esatte (es. `filters`, `source_meta`, `items_total`, errori HTTP). Mitigazione:
   congelare un contratto OpenAPI/JSON e far girare i test Python esistenti
   contro il nuovo server come test black-box.
3. **Persistenza e migrazioni**: DB v2, backup multisource, impostazioni runtime,
   auth AO3, ripristino job all'avvio. Mitigazione: riusare la stessa `library.db`
   e testare migrazioni su copie di DB reali/anonimizzate.
4. **Job manager**: pause/resume/cancel, priorità, per-work lock, bulk collector
   che accoda job figli, conversioni indipendenti dalla coda download. Mitigazione:
   portare prima la macchina a stati e i test di integrazione, poi i worker.
5. **Parità EPUB Niman**: normalizzazione XHTML, escaping, `note-N.xhtml`, CSS e
   OPF. Mitigazione: test di confronto file-per-file contro l'export di
   riferimento (già presenti per il server Python).
6. **Doppia manutenzione**: durante il porting bisogna evitare che Python e
   Rust/Go divergano. Mitigazione: nuovo server dietro feature flag, CI che
   esegue gli stessi test di contratto su entrambi, switch solo a parità
   raggiunta.

## Piano consigliato se si decide di portare

1. **Fase 0 – Contratto**: congelare API JSON, schema DB, layout download e
   comportamento errori/rate limit; aggiungere test di contratto black-box.
2. **Fase 1 – Scheletro Go**: `net/http`/Chi, SQLite (`modernc.org/sqlite`),
   embedding del frontend statico, `/api/meta`, settings, migrazioni DB.
3. **Fase 2 – Job manager**: worker per sorgente, pool locale conversioni,
   recupero job all'avvio, pause/resume/cancel, bulk collector, test di
   integrazione.
4. **Fase 3 – Sorgenti**: porte in ordine AO3 (più complessa ma già coperta da
   fixture/test), FFN, Wattpad; client HTTP con TLS compatibile e limiter.
5. **Fase 4 – EPUB/reader**: portare `ao3/book.py`, `library/epub.py`,
   immagini/cache e verificare la parità con i test Niman.
6. **Fase 5 – Cutover**: eseguire i 121 test Python contro il binario Go come
   test esterni, smoke test Linux/Windows, confronto DB/risposte, poi
   sostituire gradualmente il binario Python mantenendolo come fallback.

## Conclusione

Il porting è **realistico in Go** con circa 1–2 mesi di lavoro full-time per
una parità completa, e **più oneroso in Rust** (circa 2–4 mesi) soprattutto per
job manager asincrono e client TLS/HTTP compatibili. I benefici immediati di
performance sono modesti perché l'app è dominata da rate limiting e I/O di
rete; i benefici reali sono distribuzione (binario più piccolo, cross-build più
semplice) e consumo di memoria. Per ora conviene mantenere Python; se si vuole
investire nel porting, Go è la strada consigliata, con API/DB/frontend invariati
e i test Python usati come specifica di compatibilità.

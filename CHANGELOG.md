# Changelog — rails4b_ai_flow (Rails4Business)

Tutte le modifiche significative della Rails Engine sono registrate qui, dalla più recente alla più vecchia. Versioni secondo Semantic Versioning (MAJOR.MINOR.PATCH). Durante la serie 0.x l'interfaccia può ancora evolvere.

## [Non rilasciato]

- Titolo e descrizione dello step attualmente in lavorazione possono essere aggiornati senza fermare il cronometro; resta bloccata la modifica di uno step diverso da quello con sessione attiva.
- Azioni Modifica, Elimina e Approva disponibili per ogni step anche nella vista YAML del piano associato.
- L’approvazione del piano e le modifiche strutturali non generano più automaticamente documenti Markdown.
- Revisione guidata del piano YAML: un step alla volta, approvazione provvisoria, modifica o rimozione temporanea, avanzamento consentito dopo l’esame e conferma finale.
- Le modifiche di revisione restano in sessionStorage nella scheda corrente e vengono scritte nel piano soltanto all’approvazione; importare un file YAML lo salva come proposta non approvata.
- Bozza originale richiudibile come riferimento; preservati titolo e descrizione e rimossi dal piano gli eventuali stati generati.
- Titolo e descrizione della bozza mostrati come contenuto formattato; stime convertite in ore/minuti e collegamento al piano disponibile nel breadcrumb.
- Dashboard progetti con tabella e schede Da realizzare, Aperti e Chiusi.

## [0.8.0] — 2026-12-06

- Un progetto esterno può essere usato come dima e copiato dentro uno step come progetto annidato.
- I sottostep copiati hanno sessioni, prompt e conclusione indipendenti; la dima non viene modificata.
- Lo step principale può concludersi soltanto dopo tutti i sottostep annidati.

## [0.7.1] — 2026-11-27

- Dashboard Progetti derivata dalle bozze; creazione di un progetto tramite Markdown e titolo unico di visualizzazione.
- Intestazione con avanzamento, tempo, prossima attività e ripresa del lavoro in tutte le fasi.
- Breadcrumb Progetti → Bozza → Prompt YAML → Piano YAML → Pianificazione → Step → Fase.
- Eliminazione progetto tramite la cascata esistente; nessun nuovo documento o migrazione.
- Esclusione di metodo.yml dalla ricerca di piani legacy.

## [0.7.0] — 2026-11-27

- Metodo teorico `metodo.yml` nella gemma e classe `Avanzamento` senza persistenza aggiuntiva.
- Schermate distinte Bozza, Prompt, Piano YAML e Pianificazione; numerazione 0–10 e breadcrumb persistente.
- Ripresa dalla lista delle bozze: sessione attiva o prima fase incompleta, con rilevamento dei piani non ancora approvati.
- Contatori calcolati dai file e dalle approvazioni YAML; aggiunta di step in coda senza invalidare gli step precedenti.
- Blocco della conferma di documenti assenti o vuoti; mantenute le protezioni di eliminazione e recupero.

## [0.6.2] — 2026-11-27

- Eliminazione e recupero: annullamento degli spostamenti in caso di errori I/O gestibili; conferma legata a elemento, operazione, payload e contenuto dei file.
- Piani YAML non validi: analisi con valori non verificabili e conferma aggiuntiva per il cestino, preservando il file originale.
- Eliminazione e recupero step: conservazione delle approvazioni degli step precedenti, rivalutazione degli step interessati e successivi.
- Avanzamento non valido quando la bozza cambia; controllo delle sessioni aperte nell'intero piano.
- Test di regressione per cascata, recupero, conflitti, token e simulazione di errori filesystem.

## [0.6.1] — 2026-11-27

- Eliminazione di bozze, piani e step: link GET per la sola analisi, conferma POST esplicita con CSRF e Turbo disabilitato.
- Azione Elimina bozza disponibile anche dalla bozza selezionata.
- Test aggiuntivo per bozze senza piano e controllo dei template.

## [0.6.0] — 2026-11-27

- Flusso 0–8: bozze separate, trasformazione e caricamento piano, navigazione progressiva.
- Piani sotto `piani/`, bozze obbligatorie e migrazione esplicita dei dati precedenti.
- Editor YAML strutturale per modifica, aggiunta e riordino step; ID stabili.
- Analisi d'impatto, conferma con controllo impronta, eliminazione a cascata e recupero dal cestino.
- Sessioni preservate, storico delle approvazioni invalidate e verifica coerenza bozza.
- Test aggiuntivi su migrazione, sessioni, eliminazione e recupero; nessuna integrazione AI o esecuzione Git automatica.

## [0.5.0] — 2026-11-26

- Namespace `Rails4bAiFlow`, generator `rails4b_ai_flow:install`, controller `PianiController` e route `/rails4b_ai_flow`.
- Rinominati percorsi di caricamento, viste e riferimenti interni; rimosso il vecchio entrypoint.
- Migrazione manuale del mount nell’app ospitante; schema YAML e cartella `docs_rails4b/` invariati.

## [0.4.4] — 2026-11-26

### Modificato
- Nome definitivo della gemma e repository: `rails4b_ai_flow`.
- Aggiornati gemspec, entry point Bundler e README.
- Namespace Rails4business, generator, route e dati esistenti invariati.

## [0.4.3] — 2026-11-26

### Modificato
- Nome della gemma e della repository: `rails4b_ai_flow_plan`.
- Nuovo gemspec e punto di ingresso Bundler coerenti con il nome del pacchetto.
- Aggiornate le istruzioni di installazione locale, da GitHub e di migrazione dal vecchio nome.
- Namespace interno `Rails4business`, generator `rails4business:install`, route e schema YAML invariati per compatibilità.

## [0.4.2] — 2026-11-26

### Documentazione e repository
- Aggiunto `.gitignore` per escludere pacchetti, release locali e file temporanei.
- Documentata la gestione delle versioni esclusivamente tramite Git e tag, senza archivi duplicati.
- Nessuna modifica funzionale o allo schema YAML.

## [0.4.1] — 2026-11-26

### Documentazione
- Aggiunto questo changelog, incluso anche nel pacchetto `.gem`.
- Documentato il metodo di gestione delle versioni tramite Git e tag.
- Nessuna modifica funzionale rispetto alla 0.4.0; nessuna migrazione dei dati.

## [0.4.0] — 2026-11-26

### Aggiunto
- Creazione di bozze Markdown tramite modal con titolo e descrizione.
- Archivio `docs_rails4b/bozze/`, copia del percorso relativo e del prompt per trasformare la bozza in YAML.
- Prompt `creazione_piano` personalizzabile; aggiornamento dell'elenco dei piani.
- Nessun avvio automatico dell'AI.

## [0.3.1] — 2026-11-26

### Modificato
- Un solo accordion aperto; fasi completate nel breadcrumb.
- Apertura della fase corrente e avanzamento della navigazione dopo approvazione.
- Prompt, editor e storico richiudibili; disposizione responsive dei controlli.
- Comandi Inizia, Concludi per ora, Riprendi, Completato.

## [0.3.0] — 2026-11-26

### Aggiunto
- Sessioni di lavoro nel YAML: inizio, fine, pausa, ripresa, note e modello AI facoltativo.
- Calcolo dei tempi, storico e correzione manuale degli orari.
- Conservazione dei tempi precedenti e limitazione delle sessioni contemporanee.

## [0.2.1] — 2026-11-26

### Corretto
- Sintassi ERB: blocco `unless` seguito da `elsif`.

### Aggiunto
- Due piani demo (GeneraImpresa MVP e FlowPulse Notifiche) con documenti di esempio.
- Opzione di installazione `--no-demo`; conservazione dei documenti esistenti.

## [0.2.0] — 2026-11-26

### Aggiunto
- Prompt contestuali copiabili e configurabili in `prompts.yml`.
- Protocollo di supervisione in `protocollo.md` e riferimenti per Codex e Claude Code.
- Stati di lavoro distinti dall'approvazione umana.

## [0.1.0] — 2026-11-26

### Aggiunto
- Prima Rails Engine locale, con un controller e due model Ruby senza database.
- Importazione YAML, generazione delle cartelle e dei documenti MD, accordion, breadcrumb e avanzamento.
- Conferme manuali e invalidazione delle approvazioni dopo modifiche ai documenti.
- Nessuna esecuzione automatica di agenti, Git o deploy.

## Limiti di verifica

Lo storico è ricostruito dalle versioni sviluppate finora, non da tag Git già esistenti. I test dei model e i controlli di sintassi non sostituiscono un collaudo completo di ActionView in Rails 8 e dell'interfaccia nel browser.

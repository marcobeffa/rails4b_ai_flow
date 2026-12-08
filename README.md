# rails4b_ai_flow 0.8.0 — Engine locale Rails4Business

## Progetti annidati da dima (0.8.0)

Da uno step si può scegliere un altro progetto come dima. Titolo, descrizione e step della dima vengono
copiati nel YAML dello step sotto `progetto_annidato`; la copia è indipendente e non modifica il progetto
esterno. I sottostep copiati hanno prompt, sessioni e conclusione propri e sono mostrati come sottolista
collassabile. Lo step principale può essere concluso soltanto quando tutti i sottostep sono conclusi.

La provenienza resta registrata in `progetto_annidato.origine`, ma le modifiche successive alla dima non si
propagano alle copie già create.

Ruby >= 3.2 (Rails 8 richiede Ruby >= 3.2), Rails 8. Nessun database aggiuntivo. Installare da sorgente:

```ruby
# Gemfile del progetto Rails
 gem 'rails4b_ai_flow', path: '../rails4b_ai_flow', group: :development
```

```sh
bundle install
bin/rails generate rails4b_ai_flow:install
bin/rails server -b 127.0.0.1
```

Aprire http://localhost:3000/rails4b_ai_flow. Solo ambiente development e richieste loopback. Non esporre il server tramite tunnel o proxy. Il generator aggiunge la route se manca e preserva i documenti esistenti.

## Aggiornamento alla 0.7.1

La dashboard Progetti deriva dalle bozze Markdown. Il titolo della bozza è il titolo visualizzato del progetto; il nome del file resta stabile. Nuovo progetto crea la bozza, senza file di stato aggiuntivi. La dashboard organizza i progetti in Da realizzare, Aperti e Chiusi. Aprire un progetto riprende la sessione attiva o la prima fase incompleta. Il titolo e i contatori restano visibili nel progetto; Riprendi lavoro riporta alla fase calcolata. La percentuale misura le sette fasi per step, non il tempo né la preparazione del piano. Eliminare un progetto usa la cancellazione a cascata della bozza, con anteprima e cestino. Nella vista Piano YAML ogni step associato può essere modificato, eliminato o approvato. L’approvazione registra la pianificazione nello YAML e non genera documenti Markdown: i documenti descrivono il lavoro effettivamente svolto. Nessuna migrazione o generator necessario.

Prima di associare un piano YAML alla bozza, esamina gli step uno alla volta. Per ogni step puoi approvarlo provvisoriamente, modificarne titolo, descrizione e stima oppure rimuoverlo. Dopo una modifica, lo step torna da approvare. Le modifiche restano temporanee in `sessionStorage` della scheda del browser e non aggiornano il file fino all’approvazione finale dell’intero piano. Dopo un refresh nella stessa scheda, la revisione viene ripristinata finché il YAML originale non cambia. Importare un file YAML lo salva come proposta non approvata. Il titolo e la descrizione restano quelli del piano generato; la bozza Markdown è il riferimento autorevole per la richiesta.

## Aggiornamento alla 0.6.2

Aggiornare i sorgenti e la dipendenza, riavviare Rails. Nessun generator necessario. Fare un backup di `docs_rails4b/` prima del collaudo. Le eliminazioni spostano i file nel cestino; in caso di errori I/O gestibili la gemma tenta di annullare gli spostamenti. Non è una transazione resistente a interruzioni improvvise del processo o a modifiche concorrenti esterne. I piani YAML illeggibili richiedono una conferma aggiuntiva perché non è possibile verificare le sessioni attive. Il recupero di uno step conserva i documenti e le sessioni, ma richiede una nuova approvazione dello step ripristinato e di quelli successivi. Le approvazioni precedenti restano valide. Test Ruby: 19 test, 206 asserzioni; rendering Rails 8 e browser non collaudati.

## Aggiornamento dalla 0.6.0 alla 0.6.1

Aggiorna la dipendenza con `bundle update rails4b_ai_flow` e riavvia Rails. Nessuna migrazione o reinstallazione necessaria. L’eliminazione apre una pagina di analisi in GET; soltanto la conferma POST sposta i documenti nel cestino.

## Aggiornamento alla 0.6.0

Ferma Rails, fai un backup della cartella `docs_rails4b/` e conserva `.git` della gemma. Sostituisci i sorgenti, poi:

```sh
bundle update rails4b_ai_flow
bin/rails generate rails4b_ai_flow:install --no-demo
bin/rails server -b 127.0.0.1
```

Il generator sposta i vecchi YAML e le cartelle in `docs_rails4b/piani/`, ricostruendo le bozze mancanti. Se trova una destinazione già esistente o un YAML invalido, interrompe la migrazione: risolvi il conflitto senza cancellare i dati. È possibile avviare la migrazione anche dalla pagina iniziale. I documenti, le sessioni e le impronte delle approvazioni vengono conservati. La migrazione è per piano, non una transazione globale; non modificare file da VS Code durante la procedura.

### Flusso

0 Bozze → 1 Piano (copia prompt e carica YAML) → 2 Pianificazione → 3 Progettazione → 4 Approvazione → 5 Implementazione → 6 Revisione → 7 Commit e push → 8 Deploy.

Un piano è associato a una sola bozza con lo stesso identificativo. Il prompt salva in `docs_rails4b/piani/<id>.yml`; dalla bozza seleziona Carica piano YAML generato, oppure importa un file. La gemma non avvia AI. I nuovi step vengono generati dal piano; modifica il piano tramite l'editor YAML strutturale, mantenendo gli ID. Non importare stati di approvazione dall'AI. Le modifiche strutturali richiedono un riepilogo d'impatto e conferma; gli stati invalidati sono registrati in `storico_approvazioni`. Se cambia la bozza, riconferma la coerenza del piano prima di avanzare. Il conteggio resta 7 fasi per step (2–8).

Elimina una bozza per spostare anche il suo piano e i documenti nel cestino, oppure elimina solo il piano o uno step. Il recupero avviene dal cestino, senza sovrascrivere destinazioni esistenti. Dopo la rimozione di uno step, le approvazioni degli step successivi vengono invalidate per prudenza; al recupero si invalida anche lo step ripristinato. Tempi e documenti rimangono. Il codice, Git e deploy non sono annullati. Le operazioni su più file non sono transazioni filesystem: conserva un backup. Il controller verifica che il contenuto non sia cambiato fra analisi e conferma; non modifica direttamente il codice Rails. L'analisi è documentale, non una verifica delle dipendenze del codice applicativo.

Test: `ruby -Itest -e 'Dir["test/*_test.rb"].each { |f| require_relative f }'`. Il rendering ActionView e il browser non sono stati collaudati in questo ambiente.

## Migrazione alla 0.5.0 (storico)

Arrestare il server. Conservare `docs_rails4b/` e la directory `.git` della gemma.
Sostituire i sorgenti, eliminando i vecchi file del namespace (non sovrapporre semplicemente gli ZIP).
Nel Gemfile mantenere solo `rails4b_ai_flow`. Prima di qualsiasi comando Rails, rimuovere il vecchio mount `Rails4business::Engine` da config/routes.rb (oppure sostituirlo con il nuovo mount indicato sotto).

```ruby
mount Rails4bAiFlow::Engine => "/rails4b_ai_flow" if Rails.env.development?
```

Eseguire `bundle update rails4b_ai_flow` e `bin/rails generate rails4b_ai_flow:install --no-demo`.
Il generator non riscrive i piani esistenti. Il namespace, il controller e il generator precedenti non sono più disponibili.

## Aggiornamento 0.2.1

Corretto il blocco ERB `unless` / `elsif` nella vista principale. L’installazione genera per impostazione predefinita due piani chiaramente contrassegnati come DEMO, con sei step complessivi e tutti i documenti. Non vengono eseguiti agenti, modifiche al codice applicativo, commit, push o deploy. I piani esistenti non vengono sovrascritti.

Sostituire la cartella della gemma (non la cartella `docs_rails4b` del progetto), arrestare il server e lanciare:

```sh
bundle update rails4b_ai_flow
bin/rails generate rails4b_ai_flow:install
bin/rails server -b 127.0.0.1
```

Per installare senza esempi: `bin/rails generate rails4b_ai_flow:install --no-demo`.

I piani demo sono `docs_rails4b/demo_generaimpresa_mvp.yml` e `docs_rails4b/demo_flowpulse_notifiche.yml`, con le rispettive cartelle. Gli stati sono dimostrativi; nessuna implementazione è stata approvata o eseguita.

Verifiche locali: `ruby test/piano_test.rb` e `ruby test/template_test.rb`. Il secondo test verifica la sintassi Ruby della vista con un adattamento dei blocchi degli helper Rails, non il rendering effettivo con ActionView. Rails 8 non è disponibile nell’ambiente di compilazione.

## Piano di esempio manuale

Salvare come `docs_rails4b/30_11_2026_08_50_mvp.yml` oppure importare dalla pagina:

```yaml
titolo: GeneraImpresa MVP
descrizione: Prima versione funzionante
steps:
  - id: '01_fondamenta'
    titolo: Fondamenta
    descrizione: Configurare Rails
    stima_minuti: 60
  - id: '02_progetti'
    titolo: Progetti
    descrizione: Creazione dei progetti
    stima_minuti: 120
```

Aprire il piano, generare i documenti mancanti. Le cartelle degli step usano ID stabili. Compilare i documenti con Codex o Claude in VS Code, ricaricare la pagina e confermare personalmente ogni fase. Le modifiche ai documenti invalidano la conferma e le fasi successive tramite SHA-256. Non modificare manualmente stato e impronte nel YAML. Non eseguire due salvataggi contemporanei: questa versione presuppone un singolo utente locale. Il codice non esegue Git, AI o deploy: le conferme registrano la supervisione umana. Markdown visualizzato come testo sicuro, non HTML renderizzato. I file YAML non validi non appaiono nell'elenco.

## Verifica

`ruby test/piano_test.rb` verifica la gestione dei file senza Rails. L'integrazione Rails 8 deve essere verificata nel progetto ospite. Nessuna pubblicazione su RubyGems.

## Novità 0.2.0

Dopo l’aggiornamento eseguire nuovamente `bin/rails generate rails4b_ai_flow:install` per creare protocollo.md e prompts.yml e aggiungere il riferimento in AGENTS.md e CLAUDE.md. Non vengono sovrascritti i piani. I prompt contestuali si copiano manualmente; nessun agente viene avviato. Gli stati di lavorazione sono manuali e separati dalla conferma OK. Le istruzioni per le AI non sono una barriera tecnica: configurare anche i permessi degli agenti.

## Novità 0.3.0 — Sessioni di lavoro

Ogni fase, inclusa la pianificazione, offre Inizia, Termina per ora, Riprendi e Completa e approva (OK). Il timer non avvia AI. Le sessioni hanno inizio/fine ISO 8601, modello facoltativo, nota ed esito. Sono salvate in `steps[].sessioni` nel piano YAML; nessun database. Una sola sessione aperta per progetto (fra i piani validi). Chiudere il browser non ferma il tempo: rientrare nella fase e terminarla. Gli orari delle sessioni chiuse si possono correggere in formato ISO 8601. I minuti precedenti vengono conservati in `tempo_precedente_minuti`; non vengono inventate sessioni retroattive. I totali sono calcolati dalle durate, non dal numero di approvazioni. Il contatore della fase aperta si aggiorna nel browser; i riepiloghi si aggiornano al caricamento della pagina. Gli orari sono quelli del server locale. Le scritture HTTP sono serializzate con `docs_rails4b/sessioni.lock` (file tecnico, escludibile da Git). Non modificare lo stesso YAML contemporaneamente da editor e browser; il lock non protegge modifiche esterne. Le correzioni manuali possono sovrapporsi temporalmente: controllare gli orari. Nessun commit, push, deploy o agente viene eseguito automaticamente.

Aggiornare solo la cartella della gemma, preservando `docs_rails4b`. Eseguire `bundle update rails4b_ai_flow`, poi riavviare Rails. Il generator resta facoltativo per chi ha già installato la gemma.

## 0.3.1 — Interfaccia progressiva

Una sola fase aperta, fasi approvate nel breadcrumb (consultabili), apertura automatica della prima fase non approvata o della sessione attiva. Prompt, editor e storico richiudibili. Pulsanti Inizia, Concludi per ora, Riprendi e Completato. Nessuna modifica allo schema dei dati. Le fasi future restano consultabili ma non avviabili prima delle precedenti. Rendering Rails 8 ancora da collaudare.

## 0.4.0 — Bozze del piano
In Tutti i piani, Crea bozza del piano salva titolo e descrizione in `docs_rails4b/bozze/`. Copia il prompt contestuale in VS Code: solo l'AI, su ordine umano, crea il YAML. Aggiorna l'elenco e genera i documenti mancanti dal piano. Le bozze restano recuperabili. Il prompt `creazione_piano` è personalizzabile in prompts.yml; nei file precedenti si usa il default incluso nella gemma. Non serve rilanciare il generator: la cartella nasce al primo salvataggio.

## Versioni e changelog

Conservare una sola repository Git per i sorgenti. Lo storico delle modifiche è in [CHANGELOG.md](CHANGELOG.md); le versioni sono identificate dai tag Git. Non conservare ZIP, `.gem` o cartelle `releases/` nella repository. Nessun processo automatico di pubblicazione.

### Prima pubblicazione (repository GitHub vuota già creata)

```sh
git init -b main
git add .
git diff --cached --stat
git commit -m "Release 0.5.0"
git tag -a v0.5.0 -m "Release 0.5.0"
git remote add origin git@github.com:TUO_USERNAME/rails4b_ai_flow.git
git push -u origin main
git push origin v0.5.0
```

Se esiste già una repository locale, conservare `.git/` e aggiornare i sorgenti senza reinizializzarla. Verificare `git remote -v` prima di pubblicare. Non creare tag retroattivi per versioni non presenti nello storico Git.

### Installazione da GitHub

```ruby
group :development do
  gem "rails4b_ai_flow", github: "TUO_USERNAME/rails4b_ai_flow", tag: "v0.5.0"
end
```

Per lo sviluppo locale resta disponibile `path: "../rails4b_ai_flow"`. Per ogni nuova versione aggiornare gemspec e changelog, eseguire i test, verificare il diff e creare commit e tag soltanto dopo approvazione umana. GitHub permette di scaricare i sorgenti di ogni tag senza conservare ZIP nel repository. I documenti `docs_rails4b/` dell'applicazione ospitante rimangono separati dalla gemma; non cancellarli durante gli aggiornamenti. Eventuali documenti di sviluppo della gemma stessa possono essere versionati dopo verifica dei contenuti.

## Avanzamento 0.7.0

Aggiorna con `bundle update rails4b_ai_flow` e riavvia Rails. Nessun generator o migrazione necessaria. Conserva `docs_rails4b/`. Il metodo teorico è in `lib/rails4b_ai_flow/templates/metodo.yml`; il prompt è generato dinamicamente. La lista delle bozze apre la sessione attiva, oppure la prima fase incompleta del primo step incompleto. Bozza, Prompt e Piano YAML sono schermate distinte. Le sette fasi per step (inclusa pianificazione) mantengono le chiavi YAML precedenti; commit e push restano una fase con conferma manuale. I contatori non sono salvati in un nuovo file. I documenti generati da template non implicano approvazione. Le modifiche strutturali vanno effettuate tramite l'interfaccia per invalidare coerentemente le approvazioni; il codice Git e il deploy non vengono verificati automaticamente.

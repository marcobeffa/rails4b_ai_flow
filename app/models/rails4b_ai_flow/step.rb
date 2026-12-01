module Rails4bAiFlow
  # Uno step vive soltanto nel piano YAML: nessuna cartella e nessun documento.
  # Stato manuale (da_fare → implementato → verificato), nota libera, eventuale
  # progetto collegato in bozze/ quando lo step è troppo grande.
  class Step
    STATI = %w[da_fare implementato verificato].freeze
    MODALITA = %w[implementazione progetto].freeze
    PROMPT = %w[implementazione revisione].freeze
    attr_reader :piano, :dati
    def initialize(piano, dati); @piano, @dati = piano, dati; end
    def id; dati['id']; end
    def stato; dati['stato']; end
    def note; dati['note'].to_s; end
    def progetto_collegato; dati['progetto_collegato']; end
    def approvato?; dati['approvato'] == true; end
    def implementato?; %w[implementato verificato].include?(stato); end
    def verificato?; stato == 'verificato'; end
    def modalita
      return dati['modalita'] if MODALITA.include?(dati['modalita'])
      return 'progetto' if progetto_collegato
      return 'implementazione' if stato != 'da_fare' || sessioni.any? || rilascio?
      nil
    end
    def implementazione?; modalita == 'implementazione'; end
    def progetto?; modalita == 'progetto'; end
    def lavoro_avviato?; stato != 'da_fare' || sessioni.any? || rilascio?; end
    def modalita_modificabile?; !implementazione? || !lavoro_avviato?; end
    def scegli_modalita!(valore)
      raise ArgumentError, 'Modalita step non valida' unless MODALITA.include?(valore)
      raise ArgumentError, 'Modalita dello step gia scelta' if modalita && modalita != valore
      dati['modalita'] = valore
      piano.salva!
    end
    # Rilascio facoltativo dello step (commit/push e deploy), attivato dall'utente.
    def rilascio; dati['rilascio']; end
    def rilascio?; rilascio.is_a?(Hash); end
    def rilasciato?(fase); rilascio? && rilascio[fase] == true; end
    def rilascio_da_fare?; rilascio? && !Piano::CHIUSURA.all? { |f| rilasciato?(f) }; end
    # Completo: verificato e, se previsto, rilasciato.
    def progetto_completato?
      progetto? && nome_progetto_collegato && Avanzamento.new(piano.root, nome_progetto_collegato).stato == 'Completato'
    rescue ArgumentError, Psych::Exception, SystemCallError
      false
    end
    def pronto_per_rilascio?; progetto? ? progetto_completato? : verificato?; end
    def completato?; progetto? ? progetto_completato? && rilascio? && !rilascio_da_fare? : verificato? && !rilascio_da_fare?; end
    def attiva_rilascio!
      dati['rilascio'] ||= Piano::CHIUSURA.to_h { |f| [f, false] }
      piano.salva!
    end
    def disattiva_rilascio!
      raise ArgumentError, 'Riapri prima commit e deploy dello step' if Piano::CHIUSURA.any? { |f| rilasciato?(f) }
      dati.delete('rilascio')
      piano.salva!
    end
    def aggiorna_rilascio!(fase, valore)
      raise ArgumentError, 'Rilascio non attivo per questo step' unless rilascio?
      raise ArgumentError, 'Fase non valida' unless Piano::CHIUSURA.include?(fase)
      valore = [true, '1', 'true'].include?(valore)
      raise ArgumentError, progetto? ? 'Completa prima il progetto collegato' : 'Verifica prima lo step' if valore && !pronto_per_rilascio?
      raise ArgumentError, 'Registra prima commit e push' if valore && fase == 'deploy' && !rilasciato?('commit_push')
      rilascio[fase] = valore
      rilascio['deploy'] = false if fase == 'commit_push' && !valore
      piano.salva!
    end
    def prompt_rilascio(fase)
      raise ArgumentError, 'Fase non valida' unless Piano::CHIUSURA.include?(fase)
      Piano.compila_prompt(piano.root, "#{fase}_step",
        'piano' => "docs_rails4b/piani/#{piano.nome}.yml", 'step' => id,
        'titolo' => dati['titolo'].to_s, 'descrizione' => dati['descrizione'].to_s.strip)
    end
    def approva!
      raise ArgumentError, 'Verifica prima la bozza modificata' unless piano.bozza_coerente?
      dati['approvato'] = true
      piano.salva!
    end
    def aggiorna!(stato:, note: nil)
      raise ArgumentError, 'Questo step e stato trasformato in progetto' unless implementazione?
      raise ArgumentError, 'Stato non valido' unless STATI.include?(stato)
      raise ArgumentError, 'Approva prima lo step' if stato != 'da_fare' && !approvato?
      raise ArgumentError, 'Riapri prima commit e deploy dello step' if stato != 'verificato' && Piano::CHIUSURA.any? { |f| rilasciato?(f) }
      dati['stato'] = stato
      dati['note'] = note.to_s[0, 4000] unless note.nil?
      piano.salva!
    end
    # Crea una bozza con titolo e descrizione dello step e la collega.
    def crea_progetto!(forza: false)
      raise ArgumentError, 'Progetto già collegato' if progetto_collegato
      raise ArgumentError, 'Conferma il cambio di modalita e il reset della lavorazione' if implementazione? && lavoro_avviato? && !forza
      raise ArgumentError, 'Modalita dello step non valida' if modalita && !implementazione?
      if implementazione? && lavoro_avviato?
        (dati['storico_modalita'] ||= []) << {
          'modalita'=>'implementazione', 'stato'=>stato, 'note'=>note,
          'sessioni'=>sessioni.map(&:dup), 'rilascio'=>rilascio&.dup,
          'tempo_precedente_minuti'=>dati['tempo_precedente_minuti'], 'archiviata_il'=>Time.now.iso8601
        }
        dati['stato'] = 'da_fare'; dati['note'] = ''; dati['sessioni'] = []
        dati['tempo_precedente_minuti'] = 0; dati['tempo_impiegato'] = 0; dati.delete('rilascio')
      end
      origine = "Origine: step #{id} del piano docs_rails4b/piani/#{piano.nome}.yml"
      nome = Piano.crea_bozza(piano.root, dati['titolo'], "#{dati['descrizione'].to_s.strip}\n\n#{origine}".strip)
      dati['modalita'] = 'progetto'
      dati['progetto_collegato'] = "bozze/#{nome}.md"
      dati['rilascio'] = Piano::CHIUSURA.to_h { |fase| [fase, false] }
      piano.salva!
      nome
    end
    def ritorna_a_implementazione!
      raise ArgumentError, 'Lo step non e collegato a un progetto' unless progetto? && nome_progetto_collegato
      nome = nome_progetto_collegato
      figli = Avanzamento.new(piano.root, nome).nomi_discendenti
      Piano.elimina_con_figli!(piano.root, nome, 'bozza', figli: figli)
      dati.delete('progetto_collegato')
      dati.delete('rilascio')
      dati['modalita'] = 'implementazione'
      piano.salva!
    end
    def nome_progetto_collegato
      progetto_collegato&.delete_prefix('bozze/')&.delete_suffix('.md')
    end
    # Uno step delegato a un progetto figlio prosegue nel motore di quel
    # progetto. La panoramica resta visibile e mette in evidenza lo step che
    # il figlio deve lavorare; finche il piano non e pronto segue invece il
    # normale percorso bozza/prompt/YAML del progetto.
    def destinazione
      return {piano: piano.nome, step: id} unless nome_progetto_collegato

      avanzamento = Avanzamento.new(piano.root, nome_progetto_collegato)
      destinazione = avanzamento.destinazione
      return destinazione unless destinazione[:piano]

      step = destinazione[:step] || avanzamento.piano&.steps&.first&.id
      step ? {piano: destinazione[:piano], anchor: "dettaglio-step-#{step}"} : destinazione
    end
    def prompt(tipo)
      raise ArgumentError, 'Prompt non valido' unless PROMPT.include?(tipo)
      Piano.compila_prompt(piano.root, tipo,
        'piano' => "docs_rails4b/piani/#{piano.nome}.yml",
        'step' => id,
        'titolo' => dati['titolo'].to_s,
        'descrizione' => dati['descrizione'].to_s.strip)
    end
    def sessioni; dati['sessioni']; end
    def sessione_aperta; sessioni.find { |s| s['fine'].nil? }; end
    def secondi(ora: Time.now)
      sessioni.sum do |s|
        [(s['fine'] ? Time.iso8601(s['fine']) : ora) - Time.iso8601(s['inizio']), 0].max
      end
    end
    def minuti_totali
      dati['tempo_precedente_minuti'] + (secondi / 60).floor
    end
    def avvia!(modello: '', ora: Time.now)
      if piano.steps.any?(&:sessione_aperta) || Piano.elenco(piano.root).any? { |p| p.steps.any?(&:sessione_aperta) }
        raise ArgumentError, 'Termina prima la sessione già aperta nel progetto'
      end
      sessioni << {'inizio'=>ora.iso8601, 'fine'=>nil, 'modello'=>modello.to_s[0, 200], 'note'=>''}
      piano.salva!
    end
    def termina!(note: '', ora: Time.now)
      s = sessione_aperta || raise(ArgumentError, 'Nessuna sessione aperta')
      raise ArgumentError, 'Fine precedente all’inizio' if ora < Time.iso8601(s['inizio'])
      s['fine'] = ora.iso8601
      s['note'] = note.to_s[0, 4000]
      piano.salva!
    end
    def correggi_sessione!(indice, inizio:, fine:, note:)
      indice = Integer(indice)
      raise ArgumentError, 'Indice non valido' if indice < 0
      s = sessioni.fetch(indice) { raise ArgumentError, 'Sessione inesistente' }
      raise ArgumentError, 'Termina prima la sessione' unless s['fine']
      a, b = Time.iso8601(inizio), Time.iso8601(fine)
      raise ArgumentError, 'Orari non validi' if b < a || b > Time.now
      s.merge!('inizio'=>a.iso8601, 'fine'=>b.iso8601, 'note'=>note.to_s[0,4000])
      piano.salva!
    end
  end
end

module Rails4bAiFlow
  class Step
    DOCUMENTI = {'progettazione'=>'progettazione.md', 'approvazione'=>'approvazione.md', 'implementazione'=>'implementazione.md', 'revisione'=>'revisione.yml', 'commit_push'=>'commit_push.md', 'deploy'=>'deploy.md'}.freeze
    attr_reader :piano, :dati
    def initialize(piano, dati); @piano, @dati = piano, dati; end
    def id; dati['id']; end
    def cartella; id; end
    def path(fase); Piano.percorso(piano.root, 'piani', piano.nome, cartella, DOCUMENTI.fetch(fase)); end
    def documento(fase); File.exist?(path(fase)) ? File.read(path(fase)) : ''; end
    def impronta(fase); Digest::SHA256.hexdigest(documento(fase)); end
    def ok?(fase)
      idx = Piano::FASI.index(fase)
      return false unless idx && piano.bozza_coerente?
      Piano::FASI.take(idx+1).all? do |f|
        dati['stato'][f] == true && (f == 'pianificazione' || (File.file?(path(f)) && dati['impronte'][f] == impronta(f)))
      end
    end
    def completate; Piano::FASI.count { |f| ok?(f) }; end
    STATI = %w[da_fare in_lavorazione da_supervisionare da_rivedere].freeze
    def stato(fase)
      return 'OK' if ok?(fase)
      return 'da_rivedere' if dati['stato'][fase] == true
      dati['lavorazione'].fetch(fase, 'da_fare')
    end
    def aggiorna_stato!(fase, valore)
      raise ArgumentError, 'Stato non valido' unless Piano::FASI.include?(fase) && STATI.include?(valore)
      invalida!(fase) if dati['stato'][fase] == true
      dati['lavorazione'][fase] = valore
      piano.salva!
    end
    def prompt(fase)
      path_config = Piano.percorso(piano.root, 'prompts.yml')
      path_config = File.expand_path('../../../lib/rails4b_ai_flow/templates/prompts.yml', __dir__) unless File.file?(path_config)
      prompts = YAML.safe_load(File.read(path_config), aliases: false)
      testo = prompts.fetch(fase)
      "Piano: docs_rails4b/piani/#{piano.nome}.yml\nStep: #{id} — #{dati['titolo']}\nDocumento: docs_rails4b/piani/#{piano.nome}/#{id}/#{DOCUMENTI.fetch(fase)}\n\nLeggi docs_rails4b/protocollo.md.\n#{testo}\nNon modificare stati o impronte di approvazione. Al termine fermati e attendi la supervisione umana."
    end
    def genera!
      DOCUMENTI.each do |fase, file|
        p = path(fase)
        next if File.exist?(p)
        body = case fase
        when 'progettazione' then "# #{dati['titolo']}\n\n## Obiettivo\n#{dati['descrizione']}\n\n## Problema\n\n## Soluzione\n\n## Database, model, controller, viste\n\n## Criteri di accettazione\n"
        when 'approvazione' then "# Approvazione\n\n## Decisioni\n\n## Punti da sistemare\n"
        when 'implementazione' then "# Implementazione\n\n## Prompt\nLeggi progettazione.md e approvazione.md. Implementa solo lo step approvato. Esegui i test. Non fare commit o deploy.\n\n## Risultato\n"
        when 'revisione' then "errori: []\naggiornamenti: []\ntest: []\n"
        when 'commit_push' then "# Commit e push\n\n## Test e verifica\n\n## Branch e hash commit\n\n## Esito push\n"
        else "# Deploy\n\n## Ambiente e autorizzazione\n\n## Esito e verifica\n"
        end
        Piano.scrivi(p, body)
      end
    end
    def invalida!(fase)
      Piano::FASI.drop(Piano::FASI.index(fase)).each do |f|
        if dati['stato'][f] == true
          (dati['storico_approvazioni'] ||= []) << {'fase'=>f,'impronta'=>dati['impronte'][f],'revocata_il'=>Time.now.iso8601}
        end
        dati['stato'][f] = false; dati['impronte'].delete(f); dati['lavorazione'].delete(f)
      end
    end
    def salva_documento!(fase, testo)
      raise ArgumentError, 'Documento troppo grande' if testo.bytesize > 1_000_000
      if fase == 'revisione'
        parsed = YAML.safe_load(testo, aliases: false)
        raise ArgumentError, 'Revisione YAML non valida' unless parsed.is_a?(Hash)
      end
      return if documento(fase) == testo
      Piano.scrivi(path(fase), testo); invalida!(fase); dati['lavorazione'][fase] = 'da_supervisionare'; piano.salva!
    end
    def sessioni(fase = nil)
      dati['sessioni'].select { |s| fase.nil? || s['fase'] == fase }
    end
    def sessione_aperta(fase = nil); sessioni(fase).find { |s| s['fine'].nil? }; end
    def secondi(fase = nil, ora: Time.now)
      sessioni(fase).sum do |s|
        [(s['fine'] ? Time.iso8601(s['fine']) : ora) - Time.iso8601(s['inizio']), 0].max
      end
    end
    def minuti_totali
      dati['tempo_precedente_minuti'] + (secondi(nil, ora: Time.now) / 60).floor
    end
    def avvia!(fase, modello: '', ora: Time.now)
      i = Piano::FASI.index(fase) || raise(ArgumentError, 'Fase inesistente')
      raise ArgumentError, 'Verifica prima la bozza modificata' unless piano.bozza_coerente?
      raise ArgumentError, 'Fase già approvata' if ok?(fase)
      raise ArgumentError, 'Conferma prima le fasi precedenti' if i > 0 && !ok?(Piano::FASI[i-1])
      altri = Piano.elenco(piano.root).reject { |p| p.nome == piano.nome }
      if ([piano] + altri).any? { |p| p.steps.any? { |s| s.sessione_aperta } }
        raise ArgumentError, 'Termina prima la sessione già aperta nel progetto'
      end
      dati['sessioni'] << {'fase'=>fase, 'inizio'=>ora.iso8601, 'fine'=>nil, 'modello'=>modello.to_s[0, 200], 'note'=>'', 'esito'=>'in_corso'}
      dati['lavorazione'][fase] = 'in_lavorazione'
      piano.salva!
    end
    def termina!(fase, note: '', ora: Time.now, esito: 'pausa', salva: true)
      s = sessione_aperta(fase) || raise(ArgumentError, 'Nessuna sessione aperta')
      raise ArgumentError, 'Fine precedente all’inizio' if ora < Time.iso8601(s['inizio'])
      s['fine'] = ora.iso8601
      s['note'] = note.to_s[0, 4000]
      s['esito'] = esito
      dati['lavorazione'][fase] = 'da_supervisionare'
      piano.salva! if salva
    end
    def correggi_sessione!(fase, indice, inizio:, fine:, note:)
      indice = Integer(indice)
      raise ArgumentError, 'Indice non valido' if indice < 0
      s = sessioni(fase).fetch(indice) { raise ArgumentError, 'Sessione inesistente' }
      raise ArgumentError, 'Termina prima la sessione' unless s['fine']
      a, b = Time.iso8601(inizio), Time.iso8601(fine)
      raise ArgumentError, 'Orari non validi' if b < a || b > Time.now
      s.merge!('inizio'=>a.iso8601, 'fine'=>b.iso8601, 'note'=>note.to_s[0,4000])
      piano.salva!
    end
    def conferma!(fase, minuti = nil, note: '', ora: Time.now)
      i = Piano::FASI.index(fase) || raise(ArgumentError, 'Fase inesistente')
      raise ArgumentError, 'Conferma prima le fasi precedenti' if i > 0 && !ok?(Piano::FASI[i-1])
      raise ArgumentError, 'Termina prima la sessione di un’altra fase' if sessione_aperta && !sessione_aperta(fase)
      raise ArgumentError, 'Verifica prima la bozza modificata' unless piano.bozza_coerente?
      return if ok?(fase)
      raise ArgumentError, 'Documento mancante o vuoto' if fase != 'pianificazione' && (!File.file?(path(fase)) || documento(fase).strip.empty?)
      termina!(fase, note: note, ora: ora, esito: 'completata', salva: false) if sessione_aperta(fase)
      invalida!(fase)
      dati['impronte'][fase] = impronta(fase) unless fase == 'pianificazione'
      dati['stato'][fase] = true
      dati['tempo_precedente_minuti'] = [Integer(minuti), 0].max if !minuti.nil? && minuti != '' && sessioni.empty?
      piano.salva!
    end
  end
end

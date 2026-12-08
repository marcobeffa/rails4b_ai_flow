module Rails4bAiFlow
  # Uno step vive nel YAML del progetto: titolo e comando per l'AI (descrizione),
  # sessioni di lavoro cronometrate e conclusione. Uno step troppo grande si divide in più step.
  class Step
    attr_reader :piano, :dati
    def initialize(piano, dati); @piano, @dati = piano, dati; end
    def id; dati['id']; end
    def note; dati['note'].to_s; end
    def concluso?; !dati['concluso_il'].to_s.empty?; end
    alias completato? concluso?
    def concluso_il; Time.iso8601(dati['concluso_il']) if concluso?; rescue ArgumentError; nil; end
    def progetto_annidato
      return unless dati['progetto_annidato']
      @progetto_annidato ||= ProgettoAnnidato.new(piano, self, dati['progetto_annidato'])
    end
    # Conclusione in un solo passo: ferma il cronometro e chiude lo step.
    def concludi_rapido!(note: nil, ora: Time.now)
      raise ArgumentError, 'Lo step è già concluso' if concluso?
      if progetto_annidato && !progetto_annidato.completato?
        raise ArgumentError, 'Concludi prima tutti i sottostep del progetto annidato'
      end
      if (s = sessione_aperta)
        s['fine'] = [ora, Time.iso8601(s['inizio'])].max.iso8601
        s['note'] = note.to_s[0, 4000] unless note.to_s.strip.empty?
      end
      dati['concluso_il'] = ora.iso8601
      piano.salva!
    end
    def riapri!
      raise ArgumentError, 'Lo step non e concluso' unless concluso?
      dati.delete('concluso_il')
      piano.salva!
    end
    # Testo pronto per la chat: modello del progetto con i riferimenti allo step.
    def prompt_chat
      prima, dopo = prompt_parti
      "#{prima}#{dati['descrizione'].to_s.strip}#{dopo}"
    end
    # Il modello diviso attorno al comando: [testo prima, testo dopo], con i riferimenti già compilati.
    def prompt_parti
      riferimento = piano.respond_to?(:riferimento_step) ? piano.riferimento_step(self) : id
      valori = {'piano'=>"docs_rails4b/piani/#{piano.nome}.yml", 'step'=>riferimento, 'titolo'=>dati['titolo'].to_s}
      testo = valori.reduce(piano.prompt_step_modello) { |t, (k, v)| t.gsub("%{#{k}}", v) }
      prima, dopo = testo.split('%{comando}', 2)
      [prima.to_s, dopo.to_s.gsub('%{comando}', '')]
    end
    # --- Sessioni (cronometro) ---
    def sessioni; dati['sessioni']; end
    def sessione_aperta; sessioni.find { |s| s['fine'].nil? }; end
    def secondi(ora: Time.now)
      sessioni.sum do |s|
        [(s['fine'] ? Time.iso8601(s['fine']) : ora) - Time.iso8601(s['inizio']), 0].max
      end
    end
    def minuti_totali
      dati['tempo_precedente_minuti'].to_i + (secondi / 60).floor
    end
    def avvia!(ora: Time.now)
      raise ArgumentError, 'Lo step è concluso: riaprilo prima' if concluso?
      if Piano.elenco(piano.root).any? { |p| p.steps.any? { |s| s.sessione_aperta || s.progetto_annidato&.steps&.any?(&:sessione_aperta) } }
        raise ArgumentError, 'Termina prima la sessione già aperta nel progetto'
      end
      sessioni << {'inizio'=>ora.iso8601, 'fine'=>nil, 'note'=>''}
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
      a, b = orario(inizio, s['inizio']), orario(fine, s['fine'])
      raise ArgumentError, 'Orari non validi' if b < a || b > Time.now
      s.merge!('inizio'=>a.iso8601, 'fine'=>b.iso8601, 'note'=>note.to_s[0,4000])
      piano.salva!
    end
    private
    # Orario da ISO 8601 o dal campo data/ora del browser (ora locale, al minuto).
    # Se il minuto non è cambiato tiene l'orario originale, con i secondi.
    def orario(valore, originale)
      t = begin
        Time.iso8601(valore.to_s)
      rescue ArgumentError
        Time.strptime(valore.to_s, valore.to_s.length > 16 ? '%Y-%m-%dT%H:%M:%S' : '%Y-%m-%dT%H:%M')
      end
      o = originale && Time.iso8601(originale)
      o && o.to_i / 60 == t.to_i / 60 ? o : t
    rescue ArgumentError
      raise ArgumentError, 'Orario non valido'
    end
  end
end

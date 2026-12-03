module Rails4bAiFlow
  class Avanzamento
    TITOLI_CHIUSURA = {'commit_push'=>'Commit e push', 'deploy'=>'Deploy'}.freeze
    attr_reader :nome, :piano, :errore, :root
    def initialize(root, nome)
      @root = root
      @nome = Piano.identificatore!(nome)
      @piano, @errore = Piano.piano_per_operazione(root, nome)
      @titolo = piano&.dati&.dig('titolo').to_s.strip
      @titolo = nome if @titolo.empty?
    end
    def titolo
      @titolo
    end
    def steps_totali; piano ? piano.steps.size : 0; end
    def steps_completati; piano ? piano.steps_completati : 0; end
    def percentuale; piano && !piano.steps.empty? ? piano.percentuale : 0; end
    def tempo_totale; piano ? piano.minuti_totali : 0; end
    def destinazione
      return {piano:nome} unless piano
      s = piano.steps.find(&:sessione_aperta) || piano.steps.find { |x| !x.completato? }
      return {piano:nome,step:s.id} if s
      {piano:nome}
    end
    def prossimo
      d = destinazione
      return 'File del progetto da correggere' if errore
      return 'Aggiungi il primo step' if steps_totali.zero?
      if d[:step]
        s = piano.step(d[:step])
        return "#{s.dati['titolo']} · #{s.sessione_aperta ? 'in corso' : 'da fare'}"
      end
      fase = Piano::CHIUSURA.find { |f| !piano.chiuso?(f) }
      return TITOLI_CHIUSURA.fetch(fase) if fase
      'Progetto completato'
    end

    def stato; @stato ||= calcola_stato; end

    private def calcola_stato
      return 'File del progetto da correggere' if errore
      return 'Da avviare' unless piano && piano.steps.any?
      return 'Sessione in corso' if piano.steps.any?(&:sessione_aperta)
      return 'Completato' if piano.completato?
      'Lavorazione in corso'
    end
    public

    def priorita
      case stato
      when 'Sessione in corso' then 0
      when 'File del progetto da correggere', 'Da avviare' then 1
      when 'Lavorazione in corso' then 2
      else 3
      end
    end

    def categoria
      case stato
      when 'Completato' then 'chiusi'
      when 'Sessione in corso', 'Lavorazione in corso' then 'aperti'
      else 'da_realizzare'
      end
    end
  end
end

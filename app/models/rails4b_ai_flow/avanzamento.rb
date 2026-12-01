module Rails4bAiFlow
  class Avanzamento
    METODO = File.expand_path('../../../lib/rails4b_ai_flow/templates/metodo.yml', __dir__)
    attr_reader :nome, :piano, :errore, :metodo
    def initialize(root, nome)
      @nome = Piano.identificatore!(nome)
      testo = File.read(Piano.bozza_path(root,nome))
      @titolo = testo.lines.first.to_s.sub(/^#\s+/, '').strip
      @titolo = nome if @titolo.empty?
      @metodo = YAML.safe_load(File.read(METODO), aliases: false)
      @piano, @errore = Piano.piano_per_operazione(root, nome)
      @presente = File.file?(Piano.piano_path(root,nome))
    end
    def titolo
      @titolo
    end
    def fasi; metodo.fetch('step'); end
    def steps_totali; piano ? piano.steps.size : 0; end
    def steps_completati; piano ? piano.steps.count { |s| s.completate == fasi.size } : 0; end
    def fasi_totali; steps_totali * fasi.size; end
    def fasi_completate; piano ? piano.steps.sum(&:completate) : 0; end
    def percentuale; fasi_totali.zero? ? 0 : (100.0 * fasi_completate / fasi_totali).round; end
    def tempo_totale; piano ? piano.minuti_totali : 0; end
    def percorso
      metodo.fetch('progetto') + (piano ? piano.steps.flat_map { |s| fasi.map { |f| f.merge('step'=>s.id,'ok'=>s.ok?(f['id']),'file_presente'=> !f['documento'] || File.file?(s.path(f['id']))) } } : [])
    end
    def destinazione
      return {bozza:nome,vista:'prompt'} unless @presente
      return {bozza:nome,vista:'yaml'} unless piano && piano.bozza_coerente?
      s = piano.steps.find(&:sessione_aperta)
      return {piano:nome,step:s.id,fase:s.sessione_aperta['fase']} if s
      s = piano.steps.find { |x| x.completate < fasi.size }
      return {piano:nome,step:s.id,fase:fasi.find { |f| !s.ok?(f['id']) }.fetch('id')} if s
      {piano:nome}
    end
    def prossimo
      d = destinazione
      return 'Prompt per il piano' if d[:vista] == 'prompt'
      return 'Piano YAML da verificare' if d[:vista] == 'yaml'
      return 'Pianificazione · nessuno step' if steps_totali.zero?
      return 'Piano completato' unless d[:step]
      "#{piano.step(d[:step]).dati['titolo']} · #{fasi.find { |f| f['id'] == d[:fase] }['titolo']}"
    end

    def stato
      return 'Piano YAML da correggere' if errore
      return 'Pronto per il prompt' unless @presente
      return 'Coerenza da verificare' if piano && piano.dati['bozza_impronta'] && !piano.bozza_coerente?
      return 'Sessione in corso' if piano && piano.steps.any?(&:sessione_aperta)
      d = destinazione
      return 'Pronto per il prompt' if d[:vista] == 'prompt'
      return 'Piano da verificare' if d[:vista] == 'yaml'
      return 'Completato' if percentuale == 100
      'Lavorazione in corso'
    end

    def priorita
      case stato
      when 'Sessione in corso' then 0
      when 'Piano YAML da correggere', 'Coerenza da verificare', 'Piano da verificare', 'Pronto per il prompt' then 1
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

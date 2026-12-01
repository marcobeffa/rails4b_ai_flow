module Rails4bAiFlow
  class Avanzamento
    TITOLI_CHIUSURA = {'commit_push'=>'Commit e push', 'deploy'=>'Deploy'}.freeze
    attr_reader :nome, :piano, :errore, :root
    def initialize(root, nome, visitati = [])
      @root, @visitati = root, visitati + [nome]
      @nome = Piano.identificatore!(nome)
      testo = File.read(Piano.bozza_path(root,nome))
      @titolo = testo.lines.first.to_s.sub(/^#\s+/, '').strip
      @titolo = nome if @titolo.empty?
      @piano, @errore = Piano.piano_per_operazione(root, nome)
      @presente = File.file?(Piano.piano_path(root,nome))
    end
    def titolo
      @titolo
    end
    # Progetti nati dagli step di questo piano: [[step, Avanzamento], ...].
    def figli
      @figli ||= (piano ? piano.steps : []).filter_map do |s|
        n = s.nome_progetto_collegato
        next unless n && !@visitati.include?(n) && File.file?(Piano.bozza_path(root, n))
        [s, Avanzamento.new(root, n, @visitati)]
      end
    end
    # Antenati dalla radice al padre diretto: [{'nome'=>, 'step'=>id, 'numero'=>"step n"}, ...].
    def self.antenati(root, nome, piani = Piano.elenco(root))
      padri = {}
      piani.each do |p|
        p.steps.each_with_index do |s, i|
          n = s.nome_progetto_collegato
          padri[n] ||= {'nome'=>p.nome, 'step'=>s.id, 'numero'=>"step #{i + 1}"} if n
        end
      end
      catena, corrente = [], nome
      while (padre = padri[corrente]) && catena.none? { |a| a['nome'] == padre['nome'] } && padre['nome'] != nome
        catena.unshift(padre)
        corrente = padre['nome']
      end
      catena
    end
    def nomi_discendenti; figli.flat_map { |_, a| [a.nome] + a.nomi_discendenti }; end
    def figli_aperti?; figli.any? { |_, a| a.stato != 'Completato' }; end
    # Piano già approvato ma bozza cambiata dopo l'approvazione.
    def bozza_modificata?; !!(piano && piano.dati['bozza_impronta'] && !piano.bozza_coerente?); end
    def steps_totali; piano ? piano.steps.size : 0; end
    def steps_completati; piano ? piano.steps_completati : 0; end
    def percentuale; piano && !piano.steps.empty? ? piano.percentuale : 0; end
    def tempo_totale; piano ? piano.minuti_totali : 0; end
    def destinazione
      return {bozza:nome,vista:'prompt'} unless @presente
      return {bozza:nome,vista:'yaml'} if piano&.proposta?
      return {bozza:nome,vista:'prompt',aggiorna:'1'} if bozza_modificata?
      return {bozza:nome,vista:'yaml'} unless piano && piano.bozza_coerente?
      s = piano.steps.find(&:sessione_aperta) || piano.steps.find { |x| !x.completato? }
      return {piano:nome,step:s.id} if s
      {piano:nome}
    end
    def prossimo
      d = destinazione
      return 'Aggiornamento del piano da rivedere' if piano&.proposta?
      return 'Bozza modificata · aggiorna il piano o riconferma' if d[:aggiorna]
      return 'Prompt per il piano' if d[:vista] == 'prompt'
      return 'Piano YAML da verificare' if d[:vista] == 'yaml'
      return 'Pianificazione · nessuno step' if steps_totali.zero?
      if d[:step]
        s = piano.step(d[:step])
        fase = !s.approvato? ? 'da approvare' : s.verificato? && s.rilascio_da_fare? ? 'da rilasciare' : s.stato.tr('_', ' ')
        return "#{s.dati['titolo']} · #{fase}"
      end
      fase = Piano::CHIUSURA.find { |f| !piano.chiuso?(f) }
      return TITOLI_CHIUSURA.fetch(fase) if fase
      figli_aperti? ? 'Chiudere prima i progetti collegati' : 'Piano completato'
    end

    def stato; @stato ||= calcola_stato; end

    private def calcola_stato
      return 'Piano YAML da correggere' if errore
      return 'Pronto per il prompt' unless @presente
      return 'Aggiornamento da rivedere' if piano&.proposta?
      return 'Coerenza da verificare' if piano && piano.dati['bozza_impronta'] && !piano.bozza_coerente?
      return 'Sessione in corso' if piano && piano.steps.any?(&:sessione_aperta)
      d = destinazione
      return 'Pronto per il prompt' if d[:vista] == 'prompt'
      return 'Piano da verificare' if d[:vista] == 'yaml'
      # Il padre non è chiuso finché un progetto figlio è aperto.
      return 'Completato' if piano.completato? && !figli_aperti?
      'Lavorazione in corso'
    end
    public

    def priorita
      case stato
      when 'Sessione in corso' then 0
      when 'Piano YAML da correggere', 'Coerenza da verificare', 'Aggiornamento da rivedere', 'Piano da verificare', 'Pronto per il prompt' then 1
      when 'Lavorazione in corso' then 2
      else 3
      end
    end

    def categoria
      # Un figlio aperto rende aperto anche il padre.
      return 'aperti' if stato != 'Completato' && figli.any? { |_, a| a.categoria == 'aperti' }
      case stato
      when 'Completato' then 'chiusi'
      when 'Sessione in corso', 'Lavorazione in corso', 'Aggiornamento da rivedere' then 'aperti'
      when 'Coerenza da verificare' then 'aperti'
      else 'da_realizzare'
      end
    end
  end
end

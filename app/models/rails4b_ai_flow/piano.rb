require 'open3'
require 'yaml'
require 'fileutils'
require 'tempfile'
require 'digest'
require 'date'
require 'time'
require 'securerandom'
module Rails4bAiFlow
  class Piano
    # Fasi di chiusura, una volta sola a fine piano.
    CHIUSURA = %w[commit_push deploy].freeze
    # Testo da copiare in chat per ogni step. Modificabile per progetto (chiave prompt_step nel YAML):
    # i segnaposto mantengono i riferimenti ai file anche se il testo cambia.
    PROMPT_STEP = "Leggi docs_rails4b/protocollo.md e %{piano}.\nStep: %{step} — %{titolo}\n\n%{comando}".freeze
    SEGNAPOSTO_STEP = %w[piano step titolo comando].freeze
    # Campi di lavorazione di uno step appena aggiunto.
    CAMPI_OBSOLETI = %w[approvato modalita rilascio rilascio_modalita progetto_collegato storico_modalita impronte lavorazione storico_approvazioni processo_implementato_il piano_implementazione_approvato_il stato stima_minuti tempo_impiegato].freeze
    STEP_INIZIALE = {'sessioni'=>[]}.freeze
    attr_reader :root, :nome, :dati
    def self.step_iniziale; STEP_INIZIALE.transform_values(&:dup); end
    def self.root
      Rails.root.join('docs_rails4b').to_s
    end
    def self.elenco(root = self.root)
      return [] unless File.directory?(root)
      Dir.glob(File.join(root, 'piani', '*.yml')).sort.filter_map do |path|
        new(root, File.basename(path, '.yml'))
      rescue ArgumentError, Psych::Exception, SystemCallError
        nil
      end
    end
    def self.identificatore!(value)
      raise ArgumentError, 'Nome non valido' unless value.is_a?(String) && value.match?(/\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,150}\z/)
      value
    end
    def self.percorso(root, *parts)
      root = File.expand_path(root)
      raise ArgumentError, 'Cartella simbolica non consentita' if File.symlink?(root)
      parts.reduce(root) do |base, part|
        raise ArgumentError, 'Percorso non valido' unless part.match?(/\A[a-zA-Z0-9][a-zA-Z0-9_.-]*\z/) && !%w[. ..].include?(part)
        path = File.join(base, part)
        raise ArgumentError, 'Link simbolico non consentito' if File.symlink?(path)
        path
      end
    end
    # Un progetto è un solo file: piani/<nome>.yml con titolo, descrizione (Markdown), step.
    # Dati del progetto oltre a titolo e descrizione: tutti facoltativi.
    # dominio: hostname (es. posturacorretta.org); node: slug del Node; profilo: slug del profilo proprietario;
    # responsabile: nome e cognome. Si salvano sempre come testo: vedi Contesti per i suggerimenti dal database.
    INFO_PROGETTO = %w[dominio node profilo responsabile].freeze
    ORDINE_CHIAVI = %w[titolo descrizione dominio node profilo responsabile prompt_step steps chiusura].freeze
    def self.info_pulite(valori)
      INFO_PROGETTO.to_h do |k|
        v = valori.to_h[k].to_s.strip.gsub(/\s+/, ' ')
        raise ArgumentError, "#{k.capitalize} troppo lungo" if v.bytesize > 200
        [k, v]
      end
    end
    # Responsabile proposto alla creazione: il nome configurato in git su questo computer.
    def self.responsabile_predefinito
      out, status = Open3.capture2('git', 'config', 'user.name')
      status.success? ? out.strip : ''
    rescue SystemCallError
      ''
    end
    def self.crea(root, titolo, descrizione, info = {})
      titolo = titolo.to_s.strip.gsub(/\s+/, ' ')
      descrizione = descrizione.to_s.strip
      raise ArgumentError, 'Titolo obbligatorio' if titolo.empty?
      raise ArgumentError, 'Progetto troppo grande' if titolo.bytesize > 200 || descrizione.bytesize > 100_000
      base = Time.now.strftime('%d_%m_%Y_%H_%M') + '_' + slug(titolo, 'progetto')
      nome, n = base, 1
      nome = "#{base}_#{n += 1}" while File.exist?(piano_path(root, nome)) || File.exist?(percorso(root, 'piani', nome))
      dati = {'titolo'=>titolo, 'descrizione'=>descrizione}.merge(info_pulite(info).reject { |_, v| v.empty? })
      dati.merge!('steps'=>[], 'chiusura'=>CHIUSURA.to_h { |f| [f, false] })
      scrivi(piano_path(root, nome), YAML.dump(dati))
      nome
    end
    def self.slug(testo, vuoto)
      s = testo.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, '').downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_|_\z/, '')[0, 80]
      s.empty? ? vuoto : s
    end
    # Nomi dei progetti (anche con YAML non valido), dal più recente.
    def self.nomi(root)
      Dir.glob(File.join(root, 'piani', '*.yml')).sort.reverse.filter_map do |path|
        identificatore!(File.basename(path, '.yml'))
      rescue ArgumentError
        nil
      end
    end
    # Bozza Markdown del formato precedente → [titolo, descrizione].
    def self.da_bozza(testo)
      righe = testo.to_s.gsub("\r\n", "\n").lines
      titolo = righe.first.to_s.sub(/\A#\s+/, '').strip
      [titolo, righe.drop(1).join.sub(/\A\s*## Descrizione e obiettivo[ \t]*\n+/, '').strip]
    end
    def self.bozze_da_unire?(root)
      File.directory?(File.join(root, 'bozze')) && Dir.glob(File.join(root, 'bozze', '*.md')).any?
    end
    # Migrazione dal formato a due file: la bozza entra nello YAML (titolo e descrizione)
    # e la cartella bozze/ va nel cestino come archivio. Senza YAML il progetto viene creato.
    def self.unisci_bozze!(root)
      return [] unless bozze_da_unire?(root)
      cartella = percorso(root, 'bozze')
      uniti = Dir.glob(File.join(cartella, '*.md')).sort.filter_map do |md|
        nome = identificatore!(File.basename(md, '.md')) rescue next
        titolo, descrizione = da_bozza(File.read(md))
        path = piano_path(root, nome)
        dati = File.file?(path) ? (YAML.safe_load(File.read(path), aliases: false) rescue nil) : {'steps'=>[], 'chiusura'=>CHIUSURA.to_h { |f| [f, false] }}
        next unless dati.is_a?(Hash) # YAML illeggibile: la bozza resta, da sistemare a mano
        dati['titolo'] = titolo.empty? ? (dati['titolo'] || nome) : titolo
        dati['descrizione'] = descrizione
        %w[bozza bozza_impronta].each { |k| dati.delete(k) }
        scrivi(path, YAML.dump(dati))
        md
      end
      return [] if uniti.empty?
      key = Time.now.strftime('%Y%m%d%H%M%S') + '_' + SecureRandom.hex(5)
      dir = percorso(root, 'cestino', key)
      FileUtils.mkdir_p(File.join(dir, 'bozze'))
      scrivi(File.join(dir, 'manifest.yml'), YAML.dump({'nome'=>'bozze', 'tipo'=>'archivio'}))
      uniti.each { |md| File.rename(md, File.join(dir, 'bozze', File.basename(md))) }
      Dir.rmdir(cartella) if Dir.empty?(cartella)
      uniti.map { |md| File.basename(md, '.md') }
    end
    # Prompt fisso da prompts.yml del progetto (o del template) con le variabili %{nome}.
    def self.compila_prompt(root, chiave, variabili)
      template = File.expand_path('../../../lib/rails4b_ai_flow/templates/prompts.yml', __dir__)
      config = percorso(root, 'prompts.yml')
      defaults = YAML.safe_load(File.read(template), aliases: false)
      custom = File.file?(config) ? YAML.safe_load(File.read(config), aliases: false) : {}
      testo = (custom || {}).fetch(chiave) { defaults.fetch(chiave) }.to_s
      variabili.reduce(testo) { |t, (k, v)| t.gsub("%{#{k}}", v.to_s) }
    end
    def self.leggi_yaml(text)
      raise ArgumentError, 'File troppo grande' if text.bytesize > 1_000_000
      data = YAML.safe_load(text, permitted_classes: [], aliases: false)
      raise ArgumentError, 'Piano non valido' unless data.is_a?(Hash) && data['titolo'].is_a?(String) && !data['titolo'].strip.empty? && data['steps'].is_a?(Array) && data['steps'].length.between?(0, 500)
      ids = []
      data['steps'].each do |s|
        raise ArgumentError, 'Step non valido' unless s.is_a?(Hash) && s['titolo'].is_a?(String) && !s['titolo'].strip.empty?
        s['id'] = identificatore!(s['id'].to_s)
        raise ArgumentError, 'ID duplicato' if ids.include?(s['id'])
        raise ArgumentError, 'ID riservato' if %w[viste_html dati].include?(s['id'])
        ids << s['id']
        # Campi dei flussi precedenti (approvazione, modalità, stato, stime, progetti annidati,
        # impronte dei documenti): non servono più e si tolgono al primo salvataggio.
        # Uno step è concluso se ha concluso_il; la nota resta solo se scritta.
        CAMPI_OBSOLETI.each { |k| s.delete(k) }
        s.delete_if { |k, _| k.end_with?('_impronta') }
        raise ArgumentError, 'Nota non valida' unless s['note'].nil? || s['note'].is_a?(String)
        s.delete('note') if s['note'].to_s.strip.empty?
        # Tempo registrato prima del cronometro: resta solo se maggiore di zero.
        precedente = s['tempo_precedente_minuti']
        raise ArgumentError, 'tempo_precedente_minuti non valido' unless precedente.nil? || precedente.is_a?(Integer) || (precedente.is_a?(String) && precedente.match?(/\A\d+\z/))
        precedente.to_i > 0 ? s['tempo_precedente_minuti'] = precedente.to_i : s.delete('tempo_precedente_minuti')
        s['sessioni'] ||= []
        raise ArgumentError, 'Sessioni non valide' unless s['sessioni'].is_a?(Array)
        s['sessioni'].each do |sessione|
          raise ArgumentError, 'Sessione non valida' unless sessione.is_a?(Hash) && sessione['inizio'].is_a?(String)
          %w[fase esito modello].each { |k| sessione.delete(k) }
          inizio = Time.iso8601(sessione['inizio'])
          fine = sessione['fine']
          raise ArgumentError, 'Fine sessione non valida' unless fine.nil? || (fine.is_a?(String) && Time.iso8601(fine) >= inizio)
        end
        valida_progetto_annidato!(s['progetto_annidato']) if s.key?('progetto_annidato')
      end
      raise ArgumentError, 'Modello del prompt non valido' unless data['prompt_step'].nil? || data['prompt_step'].is_a?(String)
      raise ArgumentError, 'Descrizione non valida' unless data['descrizione'].nil? || data['descrizione'].is_a?(String)
      # Formato precedente: `brand` diventa `node`, se node non è già indicato.
      if data.key?('brand')
        brand = data.delete('brand')
        data['node'] = brand.strip if data['node'].to_s.strip.empty? && brand.is_a?(String) && !brand.strip.empty?
      end
      INFO_PROGETTO.each { |k| raise ArgumentError, "#{k.capitalize} non valido" unless data[k].nil? || data[k].is_a?(String) }
      %w[bozza bozza_impronta].each { |k| data.delete(k) }
      chiusura = data['chiusura'] || {}
      raise ArgumentError, 'Chiusura non valida' unless chiusura.is_a?(Hash)
      data['chiusura'] = CHIUSURA.to_h { |f| [f, chiusura[f] == true] }
      data
    end
    def self.valida_progetto_annidato!(progetto)
      raise ArgumentError, 'Progetto annidato non valido' unless progetto.is_a?(Hash)
      raise ArgumentError, 'Titolo progetto annidato mancante' unless progetto['titolo'].is_a?(String) && !progetto['titolo'].strip.empty?
      raise ArgumentError, 'Origine progetto annidato non valida' unless progetto.dig('origine', 'piano').is_a?(String)
      identificatore!(progetto.dig('origine', 'piano'))
      steps = progetto['steps']
      raise ArgumentError, 'Sottostep non validi' unless steps.is_a?(Array) && steps.length.between?(1, 100)
      ids = []
      steps.each do |s|
        raise ArgumentError, 'Sottostep non valido' unless s.is_a?(Hash) && s['titolo'].is_a?(String) && !s['titolo'].strip.empty?
        s['id'] = identificatore!(s['id'].to_s)
        raise ArgumentError, 'ID sottostep duplicato' if ids.include?(s['id'])
        ids << s['id']
        s['sessioni'] ||= []
        raise ArgumentError, 'Sessioni sottostep non valide' unless s['sessioni'].is_a?(Array)
        s['sessioni'].each do |sessione|
          raise ArgumentError, 'Sessione sottostep non valida' unless sessione.is_a?(Hash) && sessione['inizio'].is_a?(String)
          inizio = Time.iso8601(sessione['inizio'])
          fine = sessione['fine']
          raise ArgumentError, 'Fine sessione sottostep non valida' unless fine.nil? || (fine.is_a?(String) && Time.iso8601(fine) >= inizio)
        end
      end
      true
    end
    def self.scrivi(path, text)
      FileUtils.mkdir_p(File.dirname(path))
      Tempfile.create('.r4b', File.dirname(path)) do |f|
        f.write(text); f.flush; f.fsync; File.rename(f.path, path)
      end
    end
    def self.durata(minuti)
      ore, minuti_residui = minuti.to_i.divmod(60)
      return "#{minuti_residui} min" if ore.zero?
      return "#{ore} h" if minuti_residui.zero?
      "#{ore} h #{minuti_residui} min"
    end
    # Dati fittizi, creati soltanto su richiesta del generator.
    # Non tocca progetti già presenti, nemmeno a una seconda installazione.
    def self.demo!(root)
      template = File.expand_path('../../../lib/rails4b_ai_flow/templates/demo.yml', __dir__)
      YAML.safe_load(File.read(template), aliases: false).filter_map do |sample|
        nome = identificatore!(sample.fetch('nome'))
        next if File.exist?(piano_path(root, nome)) || File.exist?(percorso(root, 'piani', nome))
        dati = leggi_yaml(YAML.dump(sample.reject { |k, _| k == 'nome' }))
        dati['steps'].each { |s| s.merge!(step_iniziale) }
        scrivi(piano_path(root, nome), YAML.dump(dati))
        nome
      end
    end
    def initialize(root, nome)
      @root, @nome = root, self.class.identificatore!(nome)
      @dati = self.class.leggi_yaml(File.read(path))
    end
    def path; self.class.percorso(root, 'piani', nome + '.yml'); end
    def steps; dati['steps'].map { |s| Step.new(self, s) }; end
    def step(id); steps.find { |s| s.id == id } || raise(ArgumentError, 'Step inesistente'); end
    def salva!
      self.class.scrivi(path, YAML.dump(dati))
    end
    def minuti_totali; steps.sum(&:minuti_totali); end
    def prompt_step_modello
      testo = dati['prompt_step'].to_s
      testo.strip.empty? ? PROMPT_STEP : testo
    end
    def prompt_step_personalizzato?; !dati['prompt_step'].to_s.strip.empty?; end
    # Salva il modello del progetto; vuoto = torna al predefinito.
    def salva_prompt_step!(testo)
      testo = testo.to_s.gsub("\r\n", "\n").strip
      raise ArgumentError, 'Modello troppo lungo' if testo.bytesize > 20_000
      mancanti = %w[piano comando].reject { |k| testo.include?("%{#{k}}") }
      raise ArgumentError, "Nel modello mancano: #{mancanti.map { |k| "%{#{k}}" }.join(', ')}" if !testo.empty? && mancanti.any?
      testo.empty? || testo == PROMPT_STEP ? dati.delete('prompt_step') : dati['prompt_step'] = testo
      salva!
    end
    def self.con_blocco(root)
      FileUtils.mkdir_p(root)
      File.open(percorso(root, 'sessioni.lock'), File::RDWR | File::CREAT, 0600) do |f|
        f.flock(File::LOCK_EX)
        yield
      end
    end
    def steps_completati; steps.count(&:completato?); end
    def steps_verificati; steps_completati; end
    def chiusura; dati['chiusura']; end
    def chiuso?(fase); chiusura[fase] == true; end
    def completato?; !steps.empty? && steps.all?(&:completato?) && CHIUSURA.all? { |f| chiuso?(f) }; end
    # Step verificati più commit/push e deploy.
    def percentuale
      totale = steps.size + CHIUSURA.size
      ((steps_completati + CHIUSURA.count { |f| chiuso?(f) }) * 100.0 / totale).round
    end
    def aggiorna_chiusura!(fase, valore)
      raise ArgumentError, 'Fase non valida' unless CHIUSURA.include?(fase)
      valore = [true, '1', 'true'].include?(valore)
      raise ArgumentError, 'Registra prima commit e push' if valore && fase == 'deploy' && !chiuso?('commit_push')
      chiusura[fase] = valore
      chiusura['deploy'] = false if fase == 'commit_push' && !valore
      salva!
    end
    def prompt_chiusura(fase)
      raise ArgumentError, 'Fase non valida' unless CHIUSURA.include?(fase)
      self.class.compila_prompt(root, fase, 'piano' => "docs_rails4b/piani/#{nome}.yml", 'titolo' => dati['titolo'].to_s)
    end
    def self.errori_piani(root)
      Dir.glob(File.join(root,'piani','*.yml')).filter_map do |f|
        begin
          new(root,File.basename(f,'.yml')); nil
        rescue ArgumentError, Psych::Exception, SystemCallError => e
          "#{File.basename(f)}: #{e.message}"
        end
      end
    end
    # Aggiunge in coda uno step scritto dall'utente: il comando per l'AI è la descrizione.
    def aggiungi_step!(titolo:, descrizione:)
      verifica_sessioni!
      ids = dati['steps'].map { |s| s['id'] }
      base = format('%02d_%s', ids.size + 1, self.class.slug(titolo, 'step'))[0, 140]
      id, n = base, 1
      id = "#{base}_#{n += 1}" while ids.include?(id)
      nuovo = {'id'=>id, 'titolo'=>titolo.to_s.strip, 'descrizione'=>descrizione.to_s.strip}
      self.class.leggi_yaml(YAML.dump({'titolo'=>dati['titolo'], 'steps'=>[nuovo]}))
      dati['steps'] << nuovo.merge(self.class.step_iniziale)
      salva!
      step(id)
    end
    def self.piano_path(root, nome)
      percorso(root, 'piani', identificatore!(nome) + '.yml')
    end
    def salva_descrizione!(titolo:, descrizione:, info: nil)
      titolo = titolo.to_s.strip.gsub(/\s+/, ' ')
      descrizione = descrizione.to_s.gsub("\r\n", "\n").strip
      raise ArgumentError, 'Titolo obbligatorio' if titolo.empty?
      raise ArgumentError, 'Descrizione troppo grande' if titolo.bytesize > 200 || descrizione.bytesize > 100_000
      dati['titolo'] = titolo
      dati['descrizione'] = descrizione
      if info
        self.class.info_pulite(info).each { |k, v| v.empty? ? dati.delete(k) : dati[k] = v }
        ordinati = ORDINE_CHIAVI.select { |k| dati.key?(k) }
        dati.replace(ordinati.to_h { |k| [k, dati[k]] }.merge(dati.except(*ordinati)))
      end
      salva!
    end
    def verifica_sessioni!
      raise ArgumentError, 'Concludi prima le sessioni attive' if steps.any?(&:sessione_aperta)
    end
    def modifica_step!(id, titolo:, descrizione:)
      corrente = step(id)
      if steps.any? { |s| s.sessione_aperta && s.id != corrente.id }
        raise ArgumentError, 'Concludi prima la sessione attiva su un altro step'
      end
      proposta = self.class.leggi_yaml(YAML.dump({
        'titolo'=>dati['titolo'], 'descrizione'=>dati['descrizione'],
        'steps'=>[{'id'=>corrente.id, 'titolo'=>titolo, 'descrizione'=>descrizione}]
      })).fetch('steps').first
      if %w[titolo descrizione].any? { |chiave| corrente.dati[chiave] != proposta[chiave] }
        corrente.dati.merge!(proposta.slice('titolo','descrizione'))
        salva!
      end
      corrente
    end
    # Copia una dima esterna dentro uno step. La copia non mantiene alcun legame operativo con la dima.
    def copia_progetto_annidato!(step_id, dima_nome, ora: Time.now)
      verifica_sessioni!
      corrente = step(step_id)
      raise ArgumentError, 'Lo step contiene già un progetto annidato' if corrente.progetto_annidato
      dima_nome = self.class.identificatore!(dima_nome)
      raise ArgumentError, 'Un progetto non può usare sé stesso come dima' if dima_nome == nome
      dima = self.class.new(root, dima_nome)
      raise ArgumentError, 'La dima non contiene step' if dima.steps.empty?
      sottostep = dima.steps.map do |s|
        {'id'=>s.id, 'titolo'=>s.dati['titolo'].to_s, 'descrizione'=>s.dati['descrizione'].to_s, 'sessioni'=>[]}
      end
      corrente.dati['progetto_annidato'] = {
        'origine'=>{'piano'=>dima.nome, 'copiato_il'=>ora.iso8601},
        'titolo'=>dima.dati['titolo'].to_s,
        'descrizione'=>dima.dati['descrizione'].to_s,
        'steps'=>sottostep
      }
      self.class.valida_progetto_annidato!(corrente.dati['progetto_annidato'])
      salva!
      corrente.progetto_annidato
    end
    def rimuovi_progetto_annidato!(step_id)
      verifica_sessioni!
      corrente = step(step_id)
      annidato = corrente.progetto_annidato || raise(ArgumentError, 'Progetto annidato inesistente')
      raise ArgumentError, 'Il progetto annidato contiene già lavorazione e non può essere eliminato' unless annidato.eliminabile?
      corrente.dati.delete('progetto_annidato')
      salva!
      true
    end
    def self.piano_per_operazione(root,nome)
      path = piano_path(root,nome)
      return [nil,nil] unless File.file?(path)
      [new(root,nome),nil]
    rescue ArgumentError, Psych::Exception => e
      [nil,e.message]
    end
    # Conseguenze di un'eliminazione (progetto intero o singolo step), con un token che
    # garantisce che nulla sia cambiato fra l'analisi e la conferma.
    def self.impatto(root, nome, tipo, id = nil, operazione: 'elimina', payload: '')
      raise ArgumentError, 'Tipo non valido' unless %w[progetto step].include?(tipo)
      raise ArgumentError, 'Operazione non valida' unless operazione == 'elimina'
      id = tipo == 'step' ? identificatore!(id) : nil
      plan = piano_path(root,nome)
      source = percorso(root,'piani',nome)
      raise ArgumentError, 'Progetto inesistente' unless File.file?(plan)
      p, errore = piano_per_operazione(root,nome)
      raise ArgumentError, "Progetto non valido: #{errore}" if errore && tipo == 'step'
      ss = p ? (tipo == 'step' ? [p.step(id)] : p.steps) : []
      paths = [plan]
      paths.concat(Dir.glob(File.join(source,'**','*'), File::FNM_DOTMATCH).reject { |x| %w[. ..].include?(File.basename(x)) }) if File.directory?(source)
      impronte = paths.sort.map do |x|
        [x, File.symlink?(x) ? "link:#{File.readlink(x)}" : File.file?(x) ? Digest::SHA256.file(x).hexdigest : File.lstat(x).ftype]
      end
      token = Digest::SHA256.hexdigest(Marshal.dump([nome,tipo,id,operazione,payload,impronte]))
      docs = paths.count { |x| x != plan && (File.file?(x) || File.symlink?(x)) && (tipo != 'step' || x.start_with?(File.join(source,id) + '/')) }
      result = {'step'=>ss.size, 'conclusi'=>ss.count(&:completato?), 'sessioni'=>ss.sum { |s| s.sessioni.size }, 'attive'=>(p ? p.steps.count(&:sessione_aperta) : 0), 'minuti'=>ss.sum(&:minuti_totali), 'documenti'=>docs, 'token'=>token}
      if errore
        %w[step conclusi sessioni attive minuti].each { |k| result[k] = nil }
        result['piano_non_valido'] = errore
      end
      result
    end
    def self.elimina!(root,nome,tipo,id=nil, consenti_non_valido: false)
      raise ArgumentError, 'Tipo non valido' unless %w[progetto step].include?(tipo)
      id = tipo == 'step' ? identificatore!(id) : nil
      plan = piano_path(root,nome)
      raise ArgumentError, 'Progetto inesistente' unless File.file?(plan)
      p, errore = piano_per_operazione(root,nome)
      raise ArgumentError, 'Progetto non valido: serve conferma specifica' if errore && (!consenti_non_valido || tipo == 'step')
      p&.verifica_sessioni!
      key = Time.now.strftime('%Y%m%d%H%M%S') + '_' + SecureRandom.hex(5)
      dir = percorso(root,'cestino',key)
      s = tipo == 'step' ? p.step(id) : nil
      source = s ? percorso(root,'piani',nome,id) : percorso(root,'piani',nome)
      raise ArgumentError, 'Cartella documenti non valida' if File.exist?(source) && !File.directory?(source)
      meta = {'nome'=>nome,'tipo'=>tipo,'id'=>id}
      if s
        meta['step'] = s.dati; meta['posizione'] = p.dati['steps'].index(s.dati)
      end
      original = File.binread(p.path) if s
      moves = []
      FileUtils.mkdir_p(dir)
      begin
        scrivi(File.join(dir,'manifest.yml'), YAML.dump(meta))
        mover = lambda do |from,to|
          File.rename(from,to)
          moves << [from,to]
        end
        if s
          mover.call(source, File.join(dir,'documenti')) if File.directory?(source)
          p.dati['steps'].delete(s.dati)
          p.salva!
        else
          mover.call(plan,File.join(dir,'piano.yml'))
          mover.call(source,File.join(dir,'documenti')) if File.directory?(source)
        end
      rescue StandardError
        moves.reverse_each { |from,to| File.rename(to,from) }
        scrivi(p.path,original) if s && File.binread(p.path) != original
        FileUtils.remove_entry(dir)
        raise
      end
      key
    end
    def self.cestino(root)
      Dir.glob(File.join(percorso(root,'cestino'),'*','manifest.yml')).sort.reverse.map do |f|
        key = File.basename(File.dirname(f)); [key,YAML.safe_load(File.read(percorso(root,'cestino',key,'manifest.yml')),aliases:false)]
      end
    end
    # Recupero dal cestino. Accetta anche gli elementi del formato precedente (tipo bozza o piano,
    # con bozza.md): la bozza torna come titolo e descrizione dentro lo YAML.
    def self.recupera!(root,key)
      dir = percorso(root,'cestino',identificatore!(key))
      manifest = percorso(dir,'manifest.yml')
      original_manifest = File.binread(manifest)
      m = YAML.safe_load(original_manifest,aliases:false)
      nome = identificatore!(m.fetch('nome')); tipo = m.fetch('tipo')
      raise ArgumentError, 'Archivio delle vecchie bozze: i file sono nella cartella del cestino, da recuperare a mano' if tipo == 'archivio'
      raise ArgumentError, 'Manifest non valido' unless %w[progetto bozza piano step].include?(tipo)
      allowed = %w[manifest.yml documenti]
      allowed += %w[piano.yml bozza.md proposta.yml] unless tipo == 'step'
      raise ArgumentError, 'Cestino con file imprevisti' unless (Dir.children(dir) - allowed).empty?
      moves = []
      p = nil
      original = nil
      mover = lambda do |from,to|
        raise ArgumentError, 'Destinazione già presente' if File.exist?(to) || File.symlink?(to)
        File.rename(from,to)
        moves << [from,to]
      end
      begin
        if tipo == 'step'
          p = new(root,nome); p.verifica_sessioni!; id = identificatore!(m.fetch('id'))
          target = percorso(root,'piani',nome,id)
          raise ArgumentError, 'Step già presente' if p.steps.any? { |s| s.id == id } || File.exist?(target)
          restored = leggi_yaml(YAML.dump({'titolo'=>'Recupero','steps'=>[m.fetch('step')]}))['steps'].first
          raise ArgumentError, 'ID dello step non coerente' unless restored['id'] == id
          posizione = [[Integer(m.fetch('posizione')),0].max,p.steps.size].min
          original = File.binread(p.path)
          FileUtils.mkdir_p(File.dirname(target))
          mover.call(percorso(dir,'documenti'),target) if File.directory?(percorso(dir,'documenti'))
          p.dati['steps'].insert(posizione,restored)
          p.salva!
        else
          plan = piano_path(root,nome); target = percorso(root,'piani',nome)
          raise ArgumentError, 'Destinazione già presente' if File.exist?(plan) || File.exist?(target)
          bozza = percorso(dir,'bozza.md')
          raise ArgumentError, 'Nel cestino non c’è il file del progetto' unless File.file?(percorso(dir,'piano.yml')) || File.file?(bozza)
          FileUtils.mkdir_p(File.dirname(plan))
          if File.file?(percorso(dir,'piano.yml'))
            mover.call(percorso(dir,'piano.yml'),plan)
          else
            scrivi(plan, YAML.dump({'steps'=>[], 'chiusura'=>CHIUSURA.to_h { |f| [f, false] }}))
            moves << [nil, plan]
          end
          if File.file?(bozza)
            titolo, descrizione = da_bozza(File.read(bozza))
            dati = YAML.safe_load(File.read(plan), aliases: false) || {}
            dati['titolo'] = titolo.empty? ? (dati['titolo'] || nome) : titolo
            dati['descrizione'] = descrizione
            %w[bozza bozza_impronta].each { |k| dati.delete(k) }
            scrivi(plan, YAML.dump(dati))
            File.unlink(bozza)
          end
          mover.call(percorso(dir,'documenti'),target) if File.directory?(percorso(dir,'documenti'))
          File.unlink(percorso(dir,'proposta.yml')) if File.file?(percorso(dir,'proposta.yml'))
        end
        File.unlink(manifest); Dir.rmdir(dir)
      rescue StandardError
        moves.reverse_each { |from,to| from ? File.rename(to,from) : (File.unlink(to) if File.exist?(to)) }
        scrivi(p.path,original) if original && File.binread(p.path) != original
        scrivi(manifest,original_manifest) unless File.exist?(manifest)
        raise
      end
    end
  end
end

require 'yaml'
require 'fileutils'
require 'tempfile'
require 'digest'
require 'date'
require 'time'
require 'securerandom'
module Rails4bAiFlow
  class Piano
    FASI = %w[pianificazione progettazione approvazione implementazione revisione commit_push deploy].freeze
    attr_reader :root, :nome, :dati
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
    def self.crea_bozza(root, titolo, descrizione)
      titolo = titolo.to_s.strip
      descrizione = descrizione.to_s.strip
      raise ArgumentError, 'Titolo e descrizione obbligatori' if titolo.empty? || descrizione.empty?
      raise ArgumentError, 'Bozza troppo grande' if titolo.bytesize > 200 || descrizione.bytesize > 100_000
      slug = titolo.unicode_normalize(:nfd).gsub(/\p{Mn}/, '').downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_|_\z/, '')[0, 80]
      slug = 'piano' if slug.empty?
      base = Time.now.strftime('%d_%m_%Y_%H_%M') + '_' + slug
      nome = base
      n = 1
      while File.exist?(percorso(root, 'bozze', nome + '.md')) || File.exist?(percorso(root, 'piani', nome + '.yml')) || File.exist?(percorso(root, 'piani', nome))
        n += 1
        nome = "#{base}_#{n}"
      end
      FileUtils.mkdir_p(percorso(root, 'piani'))
      scrivi(percorso(root, 'bozze', nome + '.md'), "# #{titolo.gsub(/\s+/, ' ')}\n\n## Descrizione e obiettivo\n\n#{descrizione}\n")
      nome
    end
    def self.bozze(root)
      dir = percorso(root, 'bozze')
      Dir.glob(File.join(dir, '*.md')).sort.reverse.filter_map do |path|
        nome = identificatore!(File.basename(path, '.md'))
        next unless File.file?(percorso(root, 'bozze', nome + '.md'))
        nome
      rescue ArgumentError
        nil
      end
    end
    def self.prompt_bozza(root, nome)
      identificatore!(nome)
      raise ArgumentError, 'Bozza inesistente' unless File.file?(percorso(root, 'bozze', nome + '.md'))
      template = File.expand_path('../../../lib/rails4b_ai_flow/templates/prompts.yml', __dir__)
      config = percorso(root, 'prompts.yml')
      defaults = YAML.safe_load(File.read(template), aliases: false)
      custom = File.file?(config) ? YAML.safe_load(File.read(config), aliases: false) : {}
      testo = (custom || {}).fetch('creazione_piano', defaults.fetch('creazione_piano'))
      testo.gsub('%{bozza}', "docs_rails4b/bozze/#{nome}.md").gsub('%{piano}', "docs_rails4b/piani/#{nome}.yml")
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
        s['stato'] ||= {}
        s['impronte'] ||= {}
        s['lavorazione'] ||= {}
        raise ArgumentError, 'Lavorazione non valida' unless s['lavorazione'].is_a?(Hash)
        raise ArgumentError, 'Stato non valido' unless s['stato'].is_a?(Hash) && s['impronte'].is_a?(Hash)
        %w[stima_minuti tempo_impiegato tempo_precedente_minuti].each do |k|
          v = s[k]
          raise ArgumentError, "#{k} non valido" unless v.nil? || v.is_a?(Integer) || (v.is_a?(Float) && v.finite?) || (v.is_a?(String) && v.match?(/\A-?\d+\z/))
        end
        s['stima_minuti'] = [s['stima_minuti'].to_i, 0].max
        s['tempo_impiegato'] = [s['tempo_impiegato'].to_i, 0].max
        s['tempo_precedente_minuti'] = [s.fetch('tempo_precedente_minuti', s['sessioni'].nil? ? s['tempo_impiegato'] : 0).to_i, 0].max
        s['sessioni'] ||= []
        s['storico_approvazioni'] ||= []
        raise ArgumentError, 'Storico non valido' unless s['storico_approvazioni'].is_a?(Array)
        raise ArgumentError, 'Sessioni non valide' unless s['sessioni'].is_a?(Array)
        s['sessioni'].each do |sessione|
          raise ArgumentError, 'Sessione non valida' unless sessione.is_a?(Hash) && FASI.include?(sessione['fase']) && sessione['inizio'].is_a?(String)
          inizio = Time.iso8601(sessione['inizio'])
          fine = sessione['fine']
          raise ArgumentError, 'Fine sessione non valida' unless fine.nil? || (fine.is_a?(String) && Time.iso8601(fine) >= inizio)
        end
      end
      data
    end
    def self.verifica_revisione!(data, revisionati:, conferma:)
      raise ArgumentError, 'Conferma di revisione obbligatoria' unless conferma == '1'
      attesi = data.fetch('steps').map { |step| step.fetch('id') }.sort
      raise ArgumentError, 'Il piano deve contenere almeno uno step' if attesi.empty?
      valido = revisionati.is_a?(Array) && revisionati.all? { |id| id.is_a?(String) } && revisionati.sort == attesi
      raise ArgumentError, 'Esamina tutti gli step prima di approvare il piano' unless valido
      true
    end
    def self.scrivi(path, text)
      FileUtils.mkdir_p(File.dirname(path))
      Tempfile.create('.r4b', File.dirname(path)) do |f|
        f.write(text); f.flush; f.fsync; File.rename(f.path, path)
      end
    end
    def self.importa(root, nome, text, bozza: nome)
      nome = identificatore!(nome)
      raise ArgumentError, 'Nome riservato' if nome == 'prompts'
      data = leggi_yaml(text)
      raise ArgumentError, 'Bozza obbligatoria' unless bozza == nome && File.file?(percorso(root, 'bozze', nome + '.md'))
      data['bozza'] = 'bozze/' + nome + '.md'
      data['bozza_impronta'] = Digest::SHA256.file(percorso(root, 'bozze', nome + '.md')).hexdigest
      path = percorso(root, 'piani', nome + '.yml')
      raise ArgumentError, 'Piano già esistente' if File.exist?(path) || File.exist?(percorso(root, 'piani', nome))
      data['steps'].each { |s| s['stato'] = {}; s['impronte'] = {}; s['lavorazione'] = {}; s['sessioni'] = []; s['tempo_precedente_minuti'] = 0; s['tempo_impiegato'] = 0; s['storico_approvazioni'] = [] }
      scrivi(path, YAML.dump(data))
      new(root, nome).tap(&:genera!)
    end
    def self.salva_proposta!(root, nome, text)
      nome = identificatore!(nome)
      raise ArgumentError, 'Bozza obbligatoria' unless File.file?(bozza_path(root,nome))
      path = piano_path(root,nome)
      raise ArgumentError, 'Piano già esistente' if File.exist?(path) || File.exist?(percorso(root,'piani',nome))
      data = leggi_yaml(text)
      data['steps'].each { |step| step.select! { |chiave, _| %w[id titolo descrizione stima_minuti].include?(chiave) } }
      proposta = data.slice('titolo','descrizione','steps')
      scrivi(path, YAML.dump(proposta))
      new(root,nome)
    end
    def self.durata(minuti)
      ore, minuti_residui = minuti.to_i.divmod(60)
      return "#{minuti_residui} min" if ore.zero?
      return "#{ore} h" if minuti_residui.zero?
      "#{ore} h #{minuti_residui} min"
    end
    # Dati fittizi, creati soltanto su richiesta del generator.
    # Non tocca piani o cartelle già presenti, nemmeno a una seconda installazione.
    def self.demo!(root)
      template = File.expand_path('../../../lib/rails4b_ai_flow/templates/demo.yml', __dir__)
      YAML.safe_load(File.read(template), aliases: false).filter_map do |sample|
        nome = sample.fetch('nome')
        next if File.exist?(percorso(root, 'piani', nome + '.yml')) || File.exist?(percorso(root, 'piani', nome))
        scrivi(percorso(root, 'bozze', nome + '.md'), "# #{sample['titolo']}\n\n#{sample['descrizione']}\n") unless File.exist?(percorso(root, 'bozze', nome + '.md'))
        piano = importa(root, nome, YAML.dump(sample.reject { |k, _| k == 'nome' }))
        piano.steps.each_with_index do |step, index|
          step.salva_documento!('progettazione', "# #{step.dati['titolo']} — DEMO\n\n## Obiettivo\n#{step.dati['descrizione']}\n\n## Soluzione ipotetica\n#{step.dati['esempio']}\n\n## Criteri di accettazione\nVerificare il comportamento in locale.\n\n> Documento dimostrativo, non una soluzione verificata.\n")
          step.salva_documento!('approvazione', "# Approvazione — DEMO\n\n## Decisioni\nEsempio di decisione: mantenere la soluzione minima.\n\n## Punti da sistemare\nVerificare il codice reale prima di procedere.\n")
          step.salva_documento!('implementazione', "# Implementazione — DEMO\n\n## Prompt\nLeggi progettazione.md e approvazione.md. Attendi un ordine esplicito.\n\n## Risultato\nNessuna implementazione reale eseguita.\n")
          step.salva_documento!('revisione', YAML.dump({'errori'=>[], 'aggiornamenti'=>['Esempio: verificare i test nel progetto reale'], 'test'=>[]}))
          # Nessuna approvazione effettiva: simuliamo stati di lavorazione soltanto.
          step.aggiorna_stato!('progettazione', index.zero? ? 'da_supervisionare' : 'da_fare')
          step.aggiorna_stato!('approvazione', 'da_fare')
          step.aggiorna_stato!('implementazione', 'da_fare')
          step.aggiorna_stato!('revisione', 'da_fare')
          # La pianificazione del piano fittizio è già definita, non è un'approvazione del codice.
          step.conferma!('pianificazione', 0) if index.zero?
        end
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
      steps.each { |s| s.dati['tempo_impiegato'] = s.minuti_totali }
      self.class.scrivi(path, YAML.dump(dati))
    end
    def minuti_totali; steps.sum(&:minuti_totali); end
    def self.con_blocco(root)
      FileUtils.mkdir_p(root)
      File.open(percorso(root, 'sessioni.lock'), File::RDWR | File::CREAT, 0600) do |f|
        f.flock(File::LOCK_EX)
        yield
      end
    end
    def genera!
      steps.each(&:genera!)
      %w[viste_html dati].each { |d| FileUtils.mkdir_p(self.class.percorso(root, 'piani', nome, d)) }
    end
    def percentuale; steps.empty? ? 0 : (steps.sum(&:completate) * 100.0 / (steps.size * FASI.size)).round; end
    def self.bozza_path(root, nome)
      percorso(root, 'bozze', identificatore!(nome) + '.md')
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
    def self.legacy(root)
      Dir.glob(File.join(root, '*.yml')).reject { |p| %w[prompts.yml metodo.yml].include?(File.basename(p)) }
    end
    def self.migra!(root)
      legacy(root).each do |old|
        nome = identificatore!(File.basename(old, '.yml'))
        data = leggi_yaml(File.read(percorso(root, nome + '.yml')))
        dest = percorso(root, 'piani', nome + '.yml')
        old_dir = percorso(root, nome); new_dir = percorso(root, 'piani', nome)
        raise ArgumentError, "Conflitto migrazione: #{nome}" if File.exist?(dest) || File.exist?(new_dir)
        draft = bozza_path(root, nome)
        scrivi(draft, "# #{data['titolo']}\n\n## Bozza ricostruita dal piano precedente\n#{data['descrizione']}\n") unless File.exist?(draft)
        data['bozza'] = "bozze/#{nome}.md"
        data['bozza_impronta'] = Digest::SHA256.file(draft).hexdigest
        FileUtils.mkdir_p(File.dirname(dest))
        File.rename(old_dir, new_dir) if File.directory?(old_dir)
        begin
          scrivi(dest, YAML.dump(data))
          File.unlink(old)
        rescue StandardError
          File.unlink(dest) if File.exist?(dest)
          File.rename(new_dir, old_dir) if File.directory?(new_dir)
          raise
        end
      end
    end
    def bozza_coerente?
      p = self.class.bozza_path(root, nome)
      File.file?(p) && dati['bozza_impronta'] == Digest::SHA256.file(p).hexdigest
    end
    def self.piano_path(root, nome)
      percorso(root, 'piani', identificatore!(nome) + '.yml')
    end
    def self.salva_bozza!(root, nome, testo)
      raise ArgumentError, 'Bozza vuota o troppo grande' if testo.strip.empty? || testo.bytesize > 100_000
      p = bozza_path(root, nome)
      raise ArgumentError, 'Bozza inesistente' unless File.file?(p)
      scrivi(p, testo)
    end
    def verifica_sessioni!
      raise ArgumentError, 'Concludi prima le sessioni attive' if steps.any?(&:sessione_aperta)
    end
    def modifica!(titolo:, descrizione:, elenco:)
      verifica_sessioni!
      proposta = self.class.leggi_yaml(YAML.dump({'titolo'=>titolo, 'descrizione'=>descrizione, 'steps'=>elenco}))
      precedenti = dati['steps'].to_h { |s| [s['id'], s] }
      raise ArgumentError, 'Elimina gli step separatamente' unless (precedenti.keys - proposta['steps'].map { |s| s['id'] }).empty?
      nuovi_ids = proposta['steps'].map { |s| s['id'] }
      primo_cambio = precedenti.keys.each_index.find { |i| precedenti.keys[i] != nuovi_ids[i] }
      primo_cambio = 0 if dati['descrizione'] != descrizione
      dati['titolo'] = titolo; dati['descrizione'] = descrizione
      dati['steps'] = proposta['steps'].each_with_index.map do |s, indice|
        old = precedenti[s['id']]
        if old
          diverso = old['descrizione'] != s['descrizione'] || old['titolo'] != s['titolo']
          old.merge!(s.slice('titolo','descrizione','stima_minuti'))
          Step.new(self, old).invalida!('pianificazione') if diverso || (primo_cambio && indice >= primo_cambio)
          old
        else
          s.merge('stato'=>{}, 'impronte'=>{}, 'lavorazione'=>{}, 'sessioni'=>[], 'tempo_precedente_minuti'=>0, 'tempo_impiegato'=>0, 'storico_approvazioni'=>[])
        end
      end
      # L'ordine o l'obiettivo possono cambiare le dipendenze: conserva i documenti e i tempi.
      salva!
    end
    def modifica_step!(id, titolo:, descrizione:, stima_minuti:)
      verifica_sessioni!
      corrente = step(id)
      proposta = self.class.leggi_yaml(YAML.dump({
        'titolo'=>dati['titolo'], 'descrizione'=>dati['descrizione'],
        'steps'=>[{'id'=>corrente.id, 'titolo'=>titolo, 'descrizione'=>descrizione, 'stima_minuti'=>stima_minuti}]
      })).fetch('steps').first
      if %w[titolo descrizione stima_minuti].any? { |chiave| corrente.dati[chiave] != proposta[chiave] }
        corrente.dati.merge!(proposta.slice('titolo','descrizione','stima_minuti'))
        corrente.invalida!('pianificazione')
        salva!
      end
      corrente
    end
    def riconferma_bozza!
      verifica_sessioni!
      dati['bozza_impronta'] = Digest::SHA256.file(self.class.bozza_path(root,nome)).hexdigest
      steps.each { |s| s.invalida!('pianificazione') }
      salva!
    end
    def self.piano_per_operazione(root,nome)
      path = piano_path(root,nome)
      return [nil,nil] unless File.file?(path)
      [new(root,nome),nil]
    rescue ArgumentError, Psych::Exception => e
      [nil,e.message]
    end
    def self.impatto(root, nome, tipo, id = nil, operazione: 'elimina', payload: '')
      raise ArgumentError, 'Tipo non valido' unless %w[bozza piano step].include?(tipo)
      id = tipo == 'step' ? identificatore!(id) : nil
      draft = bozza_path(root,nome)
      plan = piano_path(root,nome)
      source = percorso(root,'piani',nome)
      p, errore = piano_per_operazione(root,nome)
      raise ArgumentError, "Piano non valido: #{errore}" if errore && (tipo == 'step' || operazione != 'elimina')
      raise ArgumentError, 'Bozza inesistente' if tipo == 'bozza' && !File.file?(draft)
      raise ArgumentError, 'Piano inesistente' if tipo != 'bozza' && !File.file?(plan)
      ss = p ? (tipo == 'step' ? [p.step(id)] : p.steps) : []
      paths = [draft,plan].select { |x| File.file?(x) }
      if File.directory?(source)
        paths.concat(Dir.glob(File.join(source,'**','*'), File::FNM_DOTMATCH).reject { |x| %w[. ..].include?(File.basename(x)) })
      end
      impronte = paths.sort.map do |x|
        [x, File.symlink?(x) ? "link:#{File.readlink(x)}" : File.file?(x) ? Digest::SHA256.file(x).hexdigest : File.lstat(x).ftype]
      end
      token = Digest::SHA256.hexdigest(Marshal.dump([nome,tipo,id,operazione,payload,impronte]))
      docs = paths.count { |x| x != draft && x != plan && (File.file?(x) || File.symlink?(x)) && (tipo != 'step' || x.start_with?(File.join(source,id) + '/')) }
      result = {'step'=>ss.size,'completati'=>ss.count { |s| s.completate == FASI.size }, 'sessioni'=>ss.sum { |s| s.sessioni.size }, 'attive'=>(p ? p.steps.count { |s| s.sessione_aperta } : 0), 'minuti'=>ss.sum(&:minuti_totali), 'documenti'=>docs, 'approvazioni'=>ss.sum(&:completate), 'commit_registrati'=>ss.count { |s| s.dati['stato']['commit_push'] == true }, 'token'=>token}
      if errore
        %w[step completati sessioni attive minuti approvazioni commit_registrati].each { |k| result[k] = nil }
        result['piano_non_valido'] = errore
      end
      result
    end
    def self.elimina!(root,nome,tipo,id=nil, consenti_non_valido: false)
      raise ArgumentError, 'Tipo non valido' unless %w[bozza piano step].include?(tipo)
      id = tipo == 'step' ? identificatore!(id) : nil
      plan = piano_path(root,nome)
      p, errore = piano_per_operazione(root,nome)
      raise ArgumentError, 'Piano inesistente' if !File.file?(plan) && tipo != 'bozza'
      raise ArgumentError, 'Piano non valido: serve conferma specifica' if errore && (!consenti_non_valido || tipo == 'step')
      p&.verifica_sessioni!
      raise ArgumentError, 'Bozza inesistente' if tipo == 'bozza' && !File.file?(bozza_path(root,nome))
      key = Time.now.strftime('%Y%m%d%H%M%S') + '_' + SecureRandom.hex(5)
      dir = percorso(root,'cestino',key)
      # Validate all sources before moving anything; roll back on ordinary I/O errors.
      source = percorso(root,'piani',nome)
      s = tipo == 'step' ? p.step(id) : nil
      source = percorso(root,'piani',nome,id) if s
      raise ArgumentError, 'Cartella documenti non valida' if File.exist?(source) && !File.directory?(source)
      draft = bozza_path(root,nome)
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
          p.steps.drop(meta['posizione']).each { |x| x.invalida!('pianificazione') }
          p.salva!
        else
          mover.call(plan,File.join(dir,'piano.yml')) if File.file?(plan)
          mover.call(source,File.join(dir,'documenti')) if File.directory?(source)
          mover.call(draft,File.join(dir,'bozza.md')) if tipo == 'bozza'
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
    def self.recupera!(root,key)
      dir = percorso(root,'cestino',identificatore!(key))
      manifest = percorso(dir,'manifest.yml')
      original_manifest = File.binread(manifest)
      m = YAML.safe_load(original_manifest,aliases:false)
      nome = identificatore!(m.fetch('nome')); tipo = m.fetch('tipo')
      raise ArgumentError, 'Manifest non valido' unless %w[bozza piano step].include?(tipo)
      allowed = %w[manifest.yml documenti]
      allowed += %w[piano.yml bozza.md] unless tipo == 'step'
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
          p.steps.drop(posizione).each { |x| x.invalida!('pianificazione') }
          p.salva!
        else
          draft = bozza_path(root,nome); plan = piano_path(root,nome); target = percorso(root,'piani',nome)
          raise ArgumentError, 'Destinazione già presente' if File.exist?(plan) || File.exist?(target) || (tipo == 'bozza' && File.exist?(draft))
          raise ArgumentError, 'Ripristina prima la bozza' if tipo == 'piano' && !File.file?(draft)
          FileUtils.mkdir_p(File.dirname(plan)); FileUtils.mkdir_p(File.dirname(draft))
          mover.call(percorso(dir,'bozza.md'),draft) if File.file?(percorso(dir,'bozza.md'))
          mover.call(percorso(dir,'piano.yml'),plan) if File.file?(percorso(dir,'piano.yml'))
          mover.call(percorso(dir,'documenti'),target) if File.directory?(percorso(dir,'documenti'))
        end
        File.unlink(manifest); Dir.rmdir(dir)
      rescue StandardError
        moves.reverse_each { |from,to| File.rename(to,from) }
        scrivi(p.path,original) if original && File.binread(p.path) != original
        scrivi(manifest,original_manifest) unless File.exist?(manifest)
        raise
      end
    end
  end
end

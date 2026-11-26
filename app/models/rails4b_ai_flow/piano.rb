require 'yaml'
require 'fileutils'
require 'tempfile'
require 'digest'
require 'date'
require 'time'
module Rails4bAiFlow
  class Piano
    FASI = %w[pianificazione progettazione approvazione implementazione revisione commit_push deploy].freeze
    attr_reader :root, :nome, :dati
    def self.root
      Rails.root.join('docs_rails4b').to_s
    end
    def self.elenco(root = self.root)
      return [] unless File.directory?(root)
      Dir.glob(File.join(root, '*.yml')).sort.filter_map do |path|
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
      while File.exist?(percorso(root, 'bozze', nome + '.md')) || File.exist?(percorso(root, nome + '.yml')) || File.exist?(percorso(root, nome))
        n += 1
        nome = "#{base}_#{n}"
      end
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
      testo.gsub('%{bozza}', "docs_rails4b/bozze/#{nome}.md").gsub('%{piano}', "docs_rails4b/#{nome}.yml")
    end
    def self.leggi_yaml(text)
      raise ArgumentError, 'File troppo grande' if text.bytesize > 1_000_000
      data = YAML.safe_load(text, permitted_classes: [], aliases: false)
      raise ArgumentError, 'Piano non valido' unless data.is_a?(Hash) && data['titolo'].is_a?(String) && !data['titolo'].strip.empty? && data['steps'].is_a?(Array) && data['steps'].length.between?(1, 500)
      ids = []
      data['steps'].each do |s|
        raise ArgumentError, 'Step non valido' unless s.is_a?(Hash) && s['titolo'].is_a?(String) && !s['titolo'].strip.empty?
        s['id'] = identificatore!(s['id'].to_s)
        raise ArgumentError, 'ID duplicato' if ids.include?(s['id'])
        ids << s['id']
        s['stato'] ||= {}
        s['impronte'] ||= {}
        s['lavorazione'] ||= {}
        raise ArgumentError, 'Lavorazione non valida' unless s['lavorazione'].is_a?(Hash)
        raise ArgumentError, 'Stato non valido' unless s['stato'].is_a?(Hash) && s['impronte'].is_a?(Hash)
        s['stima_minuti'] = [s['stima_minuti'].to_i, 0].max
        s['tempo_impiegato'] = [s['tempo_impiegato'].to_i, 0].max
        s['tempo_precedente_minuti'] = [s.fetch('tempo_precedente_minuti', s['sessioni'].nil? ? s['tempo_impiegato'] : 0).to_i, 0].max
        s['sessioni'] ||= []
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
    def self.scrivi(path, text)
      FileUtils.mkdir_p(File.dirname(path))
      Tempfile.create('.r4b', File.dirname(path)) do |f|
        f.write(text); f.flush; f.fsync; File.rename(f.path, path)
      end
    end
    def self.importa(root, nome, text)
      nome = identificatore!(nome)
      raise ArgumentError, 'Nome riservato' if nome == 'prompts'
      data = leggi_yaml(text)
      path = percorso(root, nome + '.yml')
      raise ArgumentError, 'Piano già esistente' if File.exist?(path) || File.exist?(percorso(root, nome))
      data['steps'].each { |s| s['stato'] = {}; s['impronte'] = {}; s['lavorazione'] = {}; s['sessioni'] = []; s['tempo_precedente_minuti'] = 0; s['tempo_impiegato'] = 0 }
      scrivi(path, YAML.dump(data))
      new(root, nome).tap(&:genera!)
    end
    # Dati fittizi, creati soltanto su richiesta del generator.
    # Non tocca piani o cartelle già presenti, nemmeno a una seconda installazione.
    def self.demo!(root)
      template = File.expand_path('../../../lib/rails4b_ai_flow/templates/demo.yml', __dir__)
      YAML.safe_load(File.read(template), aliases: false).filter_map do |sample|
        nome = sample.fetch('nome')
        next if File.exist?(percorso(root, nome + '.yml')) || File.exist?(percorso(root, nome))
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
    def path; self.class.percorso(root, nome + '.yml'); end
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
      %w[viste_html dati].each { |d| FileUtils.mkdir_p(self.class.percorso(root, nome, d)) }
    end
    def percentuale; (steps.sum(&:completate) * 100.0 / (steps.size * FASI.size)).round; end
  end
end

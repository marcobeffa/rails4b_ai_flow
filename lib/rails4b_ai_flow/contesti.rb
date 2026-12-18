module Rails4bAiFlow
  # Contesto di un progetto: dominio, Node e profilo.
  # Se l'app ospite ha il model configurato, la gemma ne propone gli slug dal database;
  # altrimenti il campo resta testo libero. Nel piano si salva sempre lo slug come testo.
  #
  # Configurazione nell'app ospite (facoltativa), per esempio in config/initializers/rails4b_ai_flow.rb:
  #   Rails4bAiFlow::Contesti.configura('profilo', model: 'Account', slug: 'handle', etichetta: 'name')
  #   Rails4bAiFlow::Contesti.disattiva('dominio')
  class Contesti
    CAMPI = %w[dominio node profilo].freeze
    # Numero massimo di suggerimenti caricati per campo.
    LIMITE = 2000
    Sorgente = Struct.new(:model, :slug, :etichetta, keyword_init: true)
    PREDEFINITE = {
      'dominio' => {model: 'Domain', slug: 'hostname', etichetta: 'hostname'},
      'node' => {model: 'Node', slug: 'slug', etichetta: 'title'},
      'profilo' => {model: 'Profile', slug: 'username', etichetta: 'username'}
    }.freeze

    class << self
      def sorgenti
        @sorgenti ||= PREDEFINITE.transform_values { |v| Sorgente.new(**v) }
      end

      def configura(campo, model:, slug:, etichetta: nil)
        sorgenti[campo!(campo)] = Sorgente.new(model: model.to_s, slug: slug.to_s, etichetta: (etichetta || slug).to_s)
      end

      def disattiva(campo)
        sorgenti[campo!(campo)] = nil
      end

      def ripristina!
        @sorgenti = nil
        @profili_dei_node = nil
      end

      # Funzione facoltativa dell'app ospite: riceve gli id dei Node-dominio e restituisce
      # {node_id => slug del profilo}. Senza, il profilo non viene dedotto dal Node.
      attr_accessor :profili_dei_node

      # Catalogo per i filtri: Node con genitore, domini attivi e profili dei Node-dominio.
      def catalogo
        nodi = model('node')
        domini = model('dominio')
        sn, sd = sorgenti['node'], sorgenti['dominio']
        unless nodi && domini && %w[id parent_id].all? { |c| nodi.column_names.include?(c) } && domini.column_names.include?('node_id')
          return CatalogoContesti.new
        end
        righe = nodi.order(sn.slug).limit(LIMITE).pluck('id', 'parent_id', sn.slug, sn.etichetta)
        attivi = domini.column_names.include?('active') ? domini.where('active' => true) : domini
        host_di = {}
        attivi.order(sd.slug).limit(LIMITE).pluck('node_id', sd.slug).each { |id, host| host_di[id] ||= host.to_s if id }
        profili = profili_dei_node ? profili_dei_node.call(host_di.keys).to_h : {}
        CatalogoContesti.new(nodi: righe, domini: host_di, profili: profili)
      rescue StandardError
        CatalogoContesti.new
      end

      # Il model esiste nell'app ospite, ha la colonna dello slug ed è interrogabile.
      def disponibile?(campo)
        !model(campo).nil?
      end

      # Suggerimenti [[slug, etichetta], ...] ordinati per slug; [] se il model non c'è.
      # Se il model ha una colonna `active`, propone solo i record attivi.
      def opzioni(campo)
        klass = model(campo) or return []
        sorgente = sorgenti[campo]
        relazione = klass.column_names.include?('active') ? klass.where('active' => true) : klass
        righe = relazione.order(sorgente.slug).limit(LIMITE).pluck(sorgente.slug, sorgente.etichetta)
        righe.filter_map do |slug, etichetta|
          slug = slug.to_s.strip
          next if slug.empty?
          [slug, etichetta.to_s.strip.empty? ? slug : etichetta.to_s.strip]
        end.uniq(&:first)
      rescue StandardError
        []
      end

      # Suggerimenti dei Node con etichetta "dominio · titolo", ordinati per dominio e titolo.
      # Il dominio è quello del Node-dominio più vicino risalendo i genitori (colonne `id` e `parent_id`
      # del Node, `node_id` del Domain). Se mancano queste colonne restano i suggerimenti semplici.
      def opzioni_node
        nodi = model('node') or return []
        domini = model('dominio')
        sn, sd = sorgenti['node'], sorgenti['dominio']
        colonne = nodi.column_names
        return opzioni('node') unless domini && %w[id parent_id].all? { |c| colonne.include?(c) } && domini.column_names.include?('node_id')

        righe = nodi.order(sn.slug).limit(LIMITE).pluck('id', 'parent_id', sn.slug, sn.etichetta)
        attivi = domini.column_names.include?('active') ? domini.where('active' => true) : domini
        host_di = {}
        attivi.order(sd.slug).limit(LIMITE).pluck('node_id', sd.slug).each { |id, host| host_di[id] ||= host.to_s if id }
        genitore = righe.to_h { |id, parent_id, *| [id, parent_id] }
        dominio_di = lambda do |id|
          visti = {}
          while id && !visti[id]
            return host_di[id] if host_di[id]
            visti[id] = true
            id = genitore[id]
          end
          nil
        end
        righe.filter_map do |id, _, slug, titolo|
          slug = slug.to_s.strip
          next if slug.empty?
          titolo = titolo.to_s.strip.empty? ? slug : titolo.to_s.strip
          host = dominio_di.call(id)
          [slug, host ? "#{host} · #{titolo}" : titolo, host.to_s]
        end.uniq(&:first).sort_by { |slug, etichetta, host| [host.empty? ? 1 : 0, host, etichetta, slug] }.map { |s, e, _| [s, e] }
      rescue StandardError
        opzioni('node')
      end

      # true/false se il model c'è; nil se non è verificabile (testo libero, nessun avviso).
      def esiste?(campo, valore)
        valore = valore.to_s.strip
        return nil if valore.empty?
        klass = model(campo) or return nil
        klass.where(sorgenti[campo].slug => valore).exists?
      rescue StandardError
        nil
      end

      private

      def campo!(campo)
        campo = campo.to_s
        raise ArgumentError, "Campo di contesto sconosciuto: #{campo}" unless CAMPI.include?(campo)
        campo
      end

      def model(campo)
        sorgente = sorgenti[campo!(campo)] or return nil
        klass = costante(sorgente.model) or return nil
        return nil unless %i[column_names where order pluck].all? { |m| klass.respond_to?(m) }
        klass.column_names.include?(sorgente.slug) && klass.column_names.include?(sorgente.etichetta) ? klass : nil
      rescue StandardError
        # Database non raggiungibile o tabella assente: si torna al testo libero.
        nil
      end

      def costante(nome)
        return nil if nome.to_s.empty?
        Object.const_get(nome)
      rescue NameError
        nil
      end
    end
  end
end

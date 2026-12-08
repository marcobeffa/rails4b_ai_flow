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

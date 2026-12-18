module Rails4bAiFlow
  # Catalogo dei contesti letto una volta dal database dell'app ospite: Node (con genitore),
  # domini (hostname → Node radice) e profilo di ogni Node-dominio.
  # Senza model resta vuoto e i filtri confrontano soltanto il testo scritto nei piani.
  class CatalogoContesti
    attr_reader :domini

    # nodi: [[id, parent_id, slug, titolo], ...]; domini: {node_id => hostname};
    # profili: {node_id => slug del profilo} (almeno per i Node-dominio).
    def initialize(nodi: [], domini: {}, profili: {})
      @per_id = {}
      @per_slug = {}
      nodi.each do |id, parent_id, slug, titolo|
        slug = slug.to_s.strip
        next if slug.empty?
        riga = {id: id, parent_id: parent_id, slug: slug, titolo: titolo.to_s}
        @per_id[id] = riga
        @per_slug[slug] ||= riga
      end
      @domini = domini.reject { |id, host| id.nil? || host.to_s.strip.empty? }.transform_values { |h| h.to_s.strip }
      @node_del_dominio = @domini.each_with_object({}) { |(id, host), h| h[host] ||= id }
      @profili = profili.reject { |_, p| p.to_s.strip.empty? }.transform_values { |p| p.to_s.strip }
      @figli = Hash.new { |h, k| h[k] = [] }
      @per_id.each_value { |r| @figli[r[:parent_id]] << r[:id] if r[:parent_id] }
    end

    def self.carica
      Contesti.catalogo
    end

    def vuoto?
      @per_id.empty?
    end

    def node?(slug)
      @per_slug.key?(slug.to_s.strip)
    end

    # Hostname del Node-dominio più vicino risalendo i genitori.
    def dominio_di(slug)
      id = @per_slug.dig(slug.to_s.strip, :id)
      visti = {}
      while id && !visti[id]
        return @domini[id] if @domini[id]
        visti[id] = true
        id = @per_id.dig(id, :parent_id)
      end
      nil
    end

    # Profilo del dominio del Node; se il dominio non ne ha, quello del Node stesso.
    def profilo_di(slug)
      host = dominio_di(slug)
      (host && profilo_del_dominio(host)) || @profili[@per_slug.dig(slug.to_s.strip, :id)]
    end

    def profilo_del_dominio(host)
      @profili[@node_del_dominio[host.to_s.strip]]
    end

    # Slug del Node del dominio e di tutti i suoi discendenti.
    def discendenti(host)
      radice = @node_del_dominio[host.to_s.strip] or return []
      risultato, coda, visti = [], [radice], {}
      while (id = coda.shift)
        next if visti[id]
        visti[id] = true
        risultato << @per_id[id][:slug] if @per_id[id]
        coda.concat(@figli[id])
      end
      risultato
    end

    # Hostname dei domini il cui profilo è quello indicato.
    def domini_del_profilo(profilo)
      profilo = profilo.to_s.strip
      @node_del_dominio.keys.select { |host| profilo_del_dominio(host) == profilo }.sort
    end
  end

  # Filtro della lista dei progetti per profilo, dominio e Node (uno, due o tutti e tre).
  # - node: il progetto ha quel Node; dominio e profilo vengono dedotti dal Node.
  # - dominio: il progetto ha quel dominio oppure un Node tra i discendenti del dominio.
  # - profilo: il progetto ha quel profilo oppure, se non lo indica, il profilo dedotto dal suo Node o dominio.
  class FiltroProgetti
    CAMPI = %w[profilo dominio node].freeze
    attr_reader :valori, :dedotti

    def initialize(valori, catalogo = CatalogoContesti.new)
      @catalogo = catalogo
      @valori = CAMPI.to_h { |c| [c, valori.to_h[c].to_s.strip] }
      @dedotti = {}
      node = @valori['node']
      unless node.empty?
        if @valori['dominio'].empty? && (host = catalogo.dominio_di(node))
          @dedotti['dominio'] = host
        end
        if @valori['profilo'].empty? && (profilo = catalogo.profilo_di(node))
          @dedotti['profilo'] = profilo
        end
      end
    end

    def attivo?
      @valori.values.any? { |v| !v.empty? }
    end

    # Valori scritti dall'utente, per conservare il filtro nei link (schede, azzera).
    def parametri
      @valori.reject { |_, v| v.empty? }
    end

    # Dominio con cui restringere i Node suggeriti: scritto oppure dedotto dal Node.
    def dominio_effettivo
      valore('dominio')
    end

    # Valore mostrato nel campo: scritto dall'utente oppure dedotto dal Node.
    def valore(campo)
      @valori[campo].empty? ? @dedotti[campo].to_s : @valori[campo]
    end

    # dati: hash del piano con 'profilo', 'dominio', 'node'.
    def include?(dati)
      dati = dati.to_h
      node = dati['node'].to_s.strip
      dominio = dati['dominio'].to_s.strip
      profilo = dati['profilo'].to_s.strip
      return false unless @valori['node'].empty? || node == @valori['node']
      unless @valori['dominio'].empty?
        dentro = dominio == @valori['dominio'] || (!node.empty? && @catalogo.discendenti(@valori['dominio']).include?(node))
        return false unless dentro
      end
      unless @valori['profilo'].empty?
        effettivo = profilo.empty? ? (@catalogo.profilo_di(node) || @catalogo.profilo_del_dominio(dominio)) : profilo
        return false unless effettivo == @valori['profilo']
      end
      true
    end
  end
end

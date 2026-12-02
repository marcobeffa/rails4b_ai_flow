require 'json'
module Rails4bAiFlow
  class PianiController < ActionController::Base
    protect_from_forgery with: :exception
    before_action :solo_locale
    around_action :blocco_scrittura, except: :index
    rescue_from ArgumentError, Psych::Exception, KeyError, SystemCallError do |e|
      render plain: e.message, status: :unprocessable_entity
    end
    def index
      @piani = Piano.elenco
      @legacy = Piano.legacy(Piano.root)
      @errori = Piano.errori_piani(Piano.root)
      @cestino = Piano.cestino(Piano.root)
      @bozze = Piano.bozze(Piano.root)
      @bozza = params[:bozza].presence || params[:piano].presence
      @vista = params[:vista].presence || 'bozza'
      raise ArgumentError, 'Vista non valida' unless %w[bozza prompt yaml].include?(@vista)
      @scheda = params[:scheda].presence || 'da_realizzare'
      raise ArgumentError, 'Scheda non valida' unless %w[da_realizzare aperti chiusi].include?(@scheda)
      @modifica_bozza = params[:modifica] == '1'
      @avanzamenti = @bozze.to_h { |nome| [nome, Avanzamento.new(Piano.root,nome)] }
      # I progetti nati da uno step compaiono solo annidati sotto il padre.
      figli = @avanzamenti.values.flat_map(&:nomi_discendenti)
      @bozze = @bozze.reject { |nome| figli.include?(nome) }
      @bozze = @bozze.sort_by { |nome| [@avanzamenti.fetch(nome).priorita, @avanzamenti.fetch(nome).titolo.downcase] }
      @conteggi_schede = @bozze.each_with_object(Hash.new(0)) { |nome, conteggi| conteggi[@avanzamenti.fetch(nome).categoria] += 1 }
      @bozze = @bozze.select { |nome| @avanzamenti.fetch(nome).categoria == @scheda }
      if @bozza && params[:riprendi] == '1'
        return redirect_to root_path(@avanzamenti.fetch(@bozza) { raise ArgumentError, "Progetto inesistente" }.destinazione)
      end
      @prompt_bozza = Piano.prompt_bozza(Piano.root, @bozza) if @bozza
      # Prompt di aggiornamento: piano già approvato e richiesta esplicita (bozza modificata).
      @piano_bozza = @bozza && @piani.find { |x| x.nome == @bozza }
      @aggiornamento = params[:aggiorna] == '1' && @piano_bozza&.dati&.dig('bozza_impronta')
      @collegato = @bozza && File.file?(Piano.piano_path(Piano.root,@bozza))
      @testo_bozza = File.read(Piano.bozza_path(Piano.root,@bozza)) if @bozza
      # Gerarchia: progetti padre da cui nasce questo progetto (radice → padre diretto).
      @antenati = @bozza ? Avanzamento.antenati(Piano.root, @bozza, @piani) : []
      # Nel percorso visibile compaiono solo progetti. Lo step di origine resta
      # nell'URL per riportare alla card corretta del progetto padre.
      @gerarchia_progetti = @antenati.map do |antenato|
        avanzamento = @avanzamenti[antenato['nome']]
        {'nome'=>antenato['nome'],
         'titolo'=>avanzamento&.titolo || antenato['nome'],
         'path'=>root_path(piano:antenato['nome'], anchor:"dettaglio-step-#{antenato['step']}")}
      end
      # Famiglia (radice e discendenti) per aside e linguette: solo se c'è una gerarchia.
      radice = @bozza && @avanzamenti[@antenati.first&.fetch('nome') || @bozza]
      @famiglia = radice if radice && (@antenati.any? || radice.figli.any?)
      @piano = Piano.new(Piano.root, params[:piano]) if params[:piano].present?
      if @piano && !@piano.dati['bozza_impronta']
        return redirect_to root_path(bozza:@piano.nome,vista: 'yaml')
      end
      # Senza step: panoramica del piano con commit, push e deploy.
      @step = @piano.step(params[:step]) if @piano && params[:step].present?
      render :index, layout: false
    end
    def bozza
      nome = Piano.crea_bozza(Piano.root, params[:titolo], params[:descrizione])
      redirect_to root_path(bozza: nome, vista: 'bozza'), status: :see_other
    end
    def importa
      nome = Piano.identificatore!(params[:bozza])
      file = params[:file]
      if file
        raise ArgumentError, 'Estensione non valida' unless File.extname(file.original_filename) == '.yml'
        Piano.salva_proposta!(Piano.root, nome, file.read(1_000_001))
        return redirect_to root_path(bozza:nome,vista:'yaml'), status: :see_other
      else
        raise ArgumentError, 'Bozza obbligatoria' unless File.file?(Piano.bozza_path(Piano.root,nome))
        piano = Piano.new(Piano.root,nome)
        raise ArgumentError, 'Piano già collegato' if piano.dati['bozza_impronta']
        raise ArgumentError, 'Completa la revisione guidata prima di approvare il piano' unless params[:testo].present?
        impronta = Digest::SHA256.file(piano.path).hexdigest
        unless impronta == params[:impronta]
          flash[:alert] = 'Il piano YAML è cambiato durante la revisione. Ricarica la pagina e ricontrolla gli step.'
          return redirect_to root_path(bozza:nome,vista:'yaml'), status: :see_other
        end
        proposta = Piano.leggi_yaml(params[:testo])
        begin
          revisionati = JSON.parse(params[:revisionati].to_s)
        rescue JSON::ParserError
          raise ArgumentError, 'Elenco degli step esaminati non valido'
        end
        Piano.verifica_revisione!(
          proposta,
          revisionati: revisionati,
          conferma: params[:conferma_revisione]
        )
        unless proposta['titolo'] == piano.dati['titolo'] && proposta['descrizione'] == piano.dati['descrizione']
          raise ArgumentError, 'Titolo e descrizione devono restare quelli del piano generato'
        end
        proposta['steps'].each { |step| step.select! { |chiave, _| %w[id titolo descrizione stima_minuti].include?(chiave) } }
        piano.dati.replace(proposta.slice('titolo','descrizione','steps'))
        piano.dati['steps'].each { |s| s.merge!(Piano.step_iniziale) }
        piano.dati['chiusura'] = Piano::CHIUSURA.to_h { |f| [f, false] }
        piano.dati['bozza'] = 'bozze/'+nome+'.md'
        piano.dati['bozza_impronta'] = Digest::SHA256.file(Piano.bozza_path(Piano.root,nome)).hexdigest
        piano.salva!
      end
      redirect_to root_path(piano: piano.nome), status: :see_other
    end
    def step_yaml
      nome = Piano.identificatore!(params[:piano])
      piano = Piano.new(Piano.root, nome)
      raise ArgumentError, 'Carica prima il piano dalla bozza' unless piano.dati['bozza_impronta']
      step = piano.step(params[:step])
      anchor = nil
      case params[:operazione]
      when 'approva'
        step.approva!
        indice = piano.steps.index { |item| item.id == step.id }
        prossimo = piano.steps.drop(indice + 1).find { |item| !item.approvato? }
        anchor = "step-yaml-#{prossimo.id}" if prossimo
      when 'modifica'
        piano.modifica_step!(step.id, titolo: params[:titolo], descrizione: params[:descrizione], stima_minuti: params[:stima_minuti])
        anchor = "step-yaml-#{step.id}"
      else
        raise ArgumentError, 'Operazione non valida'
      end
      redirect_to root_path(bozza:nome, vista:'yaml', anchor:anchor), status: :see_other
    end
    # Stato manuale dello step (da_fare, implementato, verificato) e nota.
    def stato
      piano, step = selezione
      step.aggiorna!(stato: params[:stato].to_s, note: params[:note])
      destinazione = params[:ritorno] == 'piano' ? root_path(piano:piano.nome, anchor:"dettaglio-step-#{step.id}") : root_path(piano:piano.nome, step:step.id)
      redirect_to destinazione, status: :see_other
    end
    # Analisi applicata dello step: incolla il testo o approva il file scritto dall'AI.
    def analisi
      piano, step = selezione
      case params[:operazione]
      when 'salva' then step.salva_processo!(params[:testo])
      when 'implementazione_eseguita' then step.conferma_implementazione!
      when 'approva_verifica' then step.approva_verifica!
      else raise ArgumentError, 'Operazione non valida'
      end
      fase = {'salva'=>'c-processo', 'implementazione_eseguita'=>'d-revisione', 'approva_verifica'=>'e-verifica'}.fetch(params[:operazione])
      destinazione = params[:ritorno] == 'piano' ? root_path(piano:piano.nome, anchor:"fase-#{step.id}-#{fase}") : root_path(piano:piano.nome, step:step.id, anchor:"fase-#{fase}")
      redirect_to destinazione, status: :see_other
    end
    # Scelta iniziale: lo step viene lavorato qui oppure delegato a un progetto figlio.
    def modalita
      piano, step = selezione
      if params[:modalita] == 'implementazione' && step.progetto?
        raise ArgumentError, 'Conferma obbligatoria' unless params[:conferma] == '1'
        step.ritorna_a_implementazione!
      else
        step.scegli_modalita!(params[:modalita].to_s)
      end
      destinazione = params[:ritorno] == 'piano' ? root_path(piano:piano.nome, anchor:"dettaglio-step-#{step.id}") : root_path(piano:piano.nome, step:step.id, anchor:'fase-a-scelta')
      redirect_to destinazione, status: :see_other
    end
    # Rilascio facoltativo dello step: attiva, disattiva o segna commit/deploy.
    def rilascio
      piano, step = selezione
      case params[:operazione]
      when 'attiva' then step.attiva_rilascio!
      when 'disattiva' then step.disattiva_rilascio!
      when 'scegli' then step.scegli_rilascio!(params[:modalita].to_s)
      when 'segna' then step.aggiorna_rilascio!(params[:fase].to_s, params[:valore])
      else raise ArgumentError, 'Operazione non valida'
      end
      destinazione = if params[:ritorno] == 'piano'
        root_path(piano: piano.nome, anchor:"dettaglio-step-#{step.id}")
      else
        root_path(piano: piano.nome, step: step.id)
      end
      redirect_to destinazione, status: :see_other
    end
    def conclusione_step
      piano, step = selezione
      case params[:operazione]
      when 'concludi' then step.concludi!
      when 'riapri' then step.riapri!
      else raise ArgumentError, 'Operazione non valida'
      end
      prossimo = piano.steps.find { |item| !item.completato? }
      destinazione = if params[:operazione] == 'concludi' && prossimo
        root_path(piano:piano.nome, anchor:"dettaglio-step-#{prossimo.id}")
      elsif params[:ritorno] == 'piano'
        root_path(piano:piano.nome, anchor:"dettaglio-step-#{step.id}")
      else
        root_path(piano:piano.nome, step:step.id, anchor:(step.progetto? ? 'fase-e-concluso' : 'fase-h-concluso'))
      end
      redirect_to destinazione, status: :see_other
    end
    # Trasforma lo step in un progetto figlio e prosegue dalla sua bozza.
    def progetto
      _piano, step = selezione
      forza = params[:conferma_cambio] == '1' && params[:conferma_visiva] == '1'
      nome = step.crea_progetto!(forza: forza)
      redirect_to root_path(bozza: nome, vista: 'bozza'), status: :see_other
    end
    # Riconferma diretta della coerenza con la bozza: non tocca stati né approvazioni.
    def riconferma
      piano = Piano.new(Piano.root, params[:piano])
      raise ArgumentError, 'Carica prima il piano dalla bozza' unless piano.dati['bozza_impronta']
      piano.riconferma_bozza!
      redirect_to root_path(Avanzamento.new(Piano.root, piano.nome).destinazione), status: :see_other
    end
    # Proposta di aggiornamento del piano: applica (fonde per id) o scarta (nel cestino).
    def aggiornamento
      piano = Piano.new(Piano.root, params[:piano])
      raise ArgumentError, 'Nessuna proposta di aggiornamento' unless piano.proposta?
      case params[:operazione]
      when 'applica'
        unless params[:impronta] == Digest::SHA256.file(piano.proposta_path).hexdigest
          flash[:alert] = 'La proposta è cambiata durante la revisione. Ricontrolla il confronto.'
          return redirect_to root_path(bozza: piano.nome, vista: 'yaml'), status: :see_other
        end
        piano.applica_proposta!
      when 'scarta' then piano.scarta_proposta!
      else raise ArgumentError, 'Operazione non valida'
      end
      redirect_to root_path(bozza: piano.nome, vista: 'yaml'), status: :see_other
    end
    def chiusura
      piano = Piano.new(Piano.root, params[:piano])
      raise ArgumentError, 'Carica prima il piano dalla bozza' unless piano.dati['bozza_impronta']
      raise ArgumentError, 'Completa prima tutti gli step' if params[:valore] == '1' && !piano.steps.all?(&:completato?)
      piano.aggiorna_chiusura!(params[:fase].to_s, params[:valore])
      redirect_to root_path(piano: piano.nome), status: :see_other
    end
    def sessione
      piano, step = selezione
      case params[:operazione]
      when 'avvia' then step.avvia!(modello: params[:modello])
      when 'pausa' then step.termina!(note: params[:note])
      when 'correggi' then step.correggi_sessione!(params[:indice], inizio: params[:inizio], fine: params[:fine], note: params[:note])
      else raise ArgumentError, 'Operazione non valida'
      end
      destinazione = params[:ritorno] == 'piano' ? root_path(piano:piano.nome, anchor:"dettaglio-step-#{step.id}") : root_path(piano:piano.nome, step:step.id)
      redirect_to destinazione, status: :see_other
    end
    def migra
      Piano.migra!(Piano.root)
      redirect_to root_path, status: :see_other
    end
    def impatto
      @nome = Piano.identificatore!(params[:nome]); @tipo = params[:tipo]; @id = params[:id]; @operazione = params[:operazione]
      raise ArgumentError, 'Operazione non valida' unless %w[elimina bozza modifica riconferma].include?(@operazione)
      raise ArgumentError, 'Tipo non valido' unless %w[bozza piano step].include?(@tipo)
      raise ArgumentError, 'Usa il modulo di modifica' if request.get? && @operazione != 'elimina'
      @payload = params[:testo].to_s
      @impatto = Piano.impatto(Piano.root,@nome,@tipo,@id, operazione:@operazione, payload:@payload)
      if @operazione == 'modifica'
        proposta = Piano.leggi_yaml(@payload); p = Piano.new(Piano.root,@nome)
        @differenze = {'Nuovi step'=>proposta['steps'].map { |x| x['id'] } - p.steps.map(&:id), 'Ordine proposto'=>proposta['steps'].map { |x| x['id'] }}
        raise ArgumentError, 'Elimina gli step separatamente' unless (p.steps.map(&:id) - proposta['steps'].map { |x| x['id'] }).empty?
      end
      render :impatto, layout: false
    end
    def struttura
      nome = Piano.identificatore!(params[:nome]); tipo = params[:tipo]; id = params[:id]; op = params[:operazione]
      raise ArgumentError, 'Conferma obbligatoria' unless params[:conferma] == '1'
      imp = Piano.impatto(Piano.root,nome,tipo,id, operazione:op, payload:params[:testo].to_s)
      unless imp['token'] == params[:token]
        flash[:alert] = 'I dati sono cambiati dopo l’analisi. Controlla il progetto e ripeti l’operazione.'
        destinazione = if tipo == 'bozza'
          root_path(bozza:nome)
        elsif File.file?(Piano.piano_path(Piano.root,nome))
          root_path(piano:nome)
        else
          root_path(bozza:nome)
        end
        return redirect_to destinazione, status: :see_other
      end
      raise ArgumentError, 'Concludi prima le sessioni attive' if imp['attive'].to_i > 0
      case op
      when 'elimina'
        if imp['figli'].any?
          raise ArgumentError, 'Il progetto ha progetti collegati: eliminali insieme o uno alla volta' unless params[:con_figli] == '1'
          Piano.elimina_con_figli!(Piano.root,nome,tipo,id, figli: imp['figli'], consenti_non_valido: params[:conferma_non_valido] == '1')
        else
          Piano.elimina!(Piano.root,nome,tipo,id, consenti_non_valido: params[:conferma_non_valido] == '1')
        end
      when 'bozza'
        Piano.salva_bozza!(Piano.root,nome,params[:testo].to_s)
      when 'modifica'
        p = Piano.new(Piano.root,nome); d = Piano.leggi_yaml(params[:testo].to_s)
        p.modifica!(titolo:d['titolo'],descrizione:d['descrizione'],elenco:d['steps'])
      when 'riconferma'
        Piano.new(Piano.root,nome).riconferma_bozza!
      else raise ArgumentError, 'Operazione non valida'
      end
      dest = if op == 'elimina' && tipo == 'bozza' then root_path
        elsif op == 'riconferma' then root_path(bozza:nome, vista:'yaml')
        elsif File.file?(Piano.piano_path(Piano.root,nome)) && !(op == 'bozza') then root_path(piano:nome)
        else root_path(bozza:nome,riprendi:1) end
      redirect_to dest, status: :see_other
    end
    def recupera
      Piano.recupera!(Piano.root,params[:chiave]); redirect_to root_path, status: :see_other
    end
    helper_method :markdown
    private
    # Markdown → HTML con redcarpet se disponibile (HTML grezzo filtrato); altrimenti testo semplice.
    def markdown(testo)
      begin
        require 'redcarpet'
      rescue LoadError
        return helpers.content_tag(:pre, testo)
      end
      renderer = Redcarpet::Render::HTML.new(filter_html: true, no_styles: true, safe_links_only: true)
      html = Redcarpet::Markdown.new(renderer, fenced_code_blocks: true, tables: true, autolink: true, no_intra_emphasis: true, strikethrough: true).render(testo.to_s)
      helpers.sanitize(html)
    end
    def blocco_scrittura(&block)
      Piano.con_blocco(Piano.root, &block)
    end
    def selezione
      piano = Piano.new(Piano.root, params[:piano]); raise ArgumentError, 'Carica prima il piano dalla bozza' unless piano.dati['bozza_impronta']; [piano, piano.step(params[:step])]
    end
    def solo_locale
      head :forbidden unless Rails.env.development? && %w[127.0.0.1 ::1].include?(request.remote_ip) && %w[127.0.0.1 ::1].include?(request.get_header('REMOTE_ADDR'))
    end
  end
end

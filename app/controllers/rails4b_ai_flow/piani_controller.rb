module Rails4bAiFlow
  # Un progetto è un file piani/<nome>.yml: titolo, descrizione, step (comandi per l'AI).
  class PianiController < ActionController::Base
    helper ContestiHelper
    protect_from_forgery with: :exception
    before_action :solo_locale
    around_action :blocco_scrittura, except: :index
    # Errore in un'azione: si torna alla stessa pagina con l'avviso in alto.
    rescue_from ArgumentError, Psych::Exception, KeyError, SystemCallError do |e|
      if request.get?
        render plain: e.message, status: :unprocessable_entity
      else
        flash[:alert] = e.message
        redirect_back fallback_location: root_path(piano: params[:piano].presence || params[:nome].presence, step: params[:step].presence), status: :see_other
      end
    end
    def index
      # Formato precedente: le bozze Markdown entrano nello YAML del progetto (una volta sola).
      Piano.con_blocco(Piano.root) { Piano.unisci_bozze!(Piano.root) } if Piano.bozze_da_unire?(Piano.root)
      # Vecchi link ?bozza= : la bozza ora è la pagina del progetto.
      if (vecchio = params[:bozza].presence) && params[:piano].blank?
        return redirect_to root_path({piano: Piano.identificatore!(vecchio)}.merge(params[:riprendi] == '1' ? {riprendi: '1'} : {}))
      end
      @piani = Piano.elenco
      @errori = Piano.errori_piani(Piano.root)
      @cestino = Piano.cestino(Piano.root)
      @progetti = Piano.nomi(Piano.root)
      @dime = Piano.elenco(Piano.root)
      @nome = params[:piano].presence && Piano.identificatore!(params[:piano])
      @scheda = params[:scheda].presence || 'da_realizzare'
      raise ArgumentError, 'Scheda non valida' unless %w[da_realizzare aperti chiusi].include?(@scheda)
      @avanzamenti = @progetti.to_h { |nome| [nome, Avanzamento.new(Piano.root, nome)] }
      raise ArgumentError, 'Progetto inesistente' if @nome && !@avanzamenti.key?(@nome)
      if @nome && params[:riprendi] == '1'
        return redirect_to root_path(@avanzamenti.fetch(@nome).destinazione)
      end
      @progetti = @progetti.sort_by { |nome| [@avanzamenti.fetch(nome).priorita, @avanzamenti.fetch(nome).titolo.downcase] }
      # Filtro per profilo, dominio e Node: si applica prima dei conteggi, così le schede contano i progetti filtrati.
      @catalogo = CatalogoContesti.carica
      @filtro = FiltroProgetti.new(params.permit(*FiltroProgetti::CAMPI).to_h, @catalogo)
      @progetti = @progetti.select { |nome| @filtro.include?(@avanzamenti.fetch(nome).piano&.dati || {}) } if @filtro.attivo?
      @conteggi_schede = @progetti.each_with_object(Hash.new(0)) { |nome, conteggi| conteggi[@avanzamenti.fetch(nome).categoria] += 1 }
      @progetti = @progetti.select { |nome| @avanzamenti.fetch(nome).categoria == @scheda }
      if @nome
        @piano = @avanzamenti.fetch(@nome).piano
        @errore_piano = @avanzamenti.fetch(@nome).errore
        @step = @piano.step(params[:step]) if @piano && params[:step].present?
      end
      render :index, layout: false
    end
    def crea
      nome = Piano.crea(Piano.root, params[:titolo], params[:descrizione], params.permit(*Piano::INFO_PROGETTO).to_h)
      redirect_to root_path(piano: nome), status: :see_other
    end
    # Titolo e descrizione del progetto, modificati dalla sua pagina.
    def descrizione
      piano = carica_piano
      piano.salva_descrizione!(titolo: params[:titolo], descrizione: params[:descrizione], info: params.permit(*Piano::INFO_PROGETTO).to_h)
      redirect_to root_path(piano: piano.nome), status: :see_other
    end
    # Aggiunta (in coda) e modifica di uno step scritto a mano.
    def step_yaml
      piano = carica_piano
      step = case params[:operazione]
      when 'aggiungi'
        piano.aggiungi_step!(titolo: params[:titolo], descrizione: params[:descrizione])
      when 'modifica'
        corrente = piano.step(params[:step])
        # Il modello del testo per la chat si modifica insieme allo step (vale per tutto il progetto).
        piano.salva_prompt_step!(params[:predefinito] == '1' ? '' : params[:modello]) if params.key?(:modello)
        piano.modifica_step!(corrente.id, titolo: params[:titolo], descrizione: params[:descrizione])
      else
        raise ArgumentError, 'Operazione non valida'
      end
      redirect_to root_path(piano: piano.nome, step: step.id), status: :see_other
    end
    def conclusione_step
      piano, step, principale = selezione
      case params[:operazione]
      when 'concludi' then step.concludi_rapido!(note: params[:note])
      when 'riapri' then step.riapri!
      else raise ArgumentError, 'Operazione non valida'
      end
      # Si resta sullo step: conclusione e sessioni restano in vista; la freccia → porta al successivo.
      redirect_to root_path(piano: piano.nome, step: principale.id, anchor: params[:sottostep].present? ? "sottostep-#{step.id}" : nil), status: :see_other
    end
    def sessione
      piano, step, principale = selezione
      case params[:operazione]
      when 'avvia' then step.avvia!
      when 'pausa' then step.termina!(note: params[:note])
      when 'correggi' then step.correggi_sessione!(params[:indice], inizio: params[:inizio], fine: params[:fine], note: params[:note])
      else raise ArgumentError, 'Operazione non valida'
      end
      redirect_to root_path(piano: piano.nome, step: principale.id, anchor: params[:sottostep].present? ? "sottostep-#{step.id}" : nil), status: :see_other
    end
    def progetto_annidato
      piano = carica_piano
      step = piano.step(params[:step])
      case params[:operazione].presence || 'copia'
      when 'copia' then piano.copia_progetto_annidato!(step.id, params[:dima])
      when 'elimina' then piano.rimuovi_progetto_annidato!(step.id)
      else raise ArgumentError, 'Operazione non valida'
      end
      redirect_to root_path(piano: piano.nome, step: step.id, anchor: 'progetto-annidato'), status: :see_other
    end
    def chiusura
      piano = carica_piano
      raise ArgumentError, 'Completa prima tutti gli step' if params[:valore] == '1' && !piano.steps.all?(&:completato?)
      piano.aggiorna_chiusura!(params[:fase].to_s, params[:valore])
      redirect_to root_path(piano: piano.nome), status: :see_other
    end
    # Eliminazione in due passi: analisi delle conseguenze, poi conferma (struttura).
    def impatto
      @nome = Piano.identificatore!(params[:nome]); @tipo = params[:tipo]; @id = params[:id]; @operazione = 'elimina'
      @payload = ''
      @impatto = Piano.impatto(Piano.root, @nome, @tipo, @id)
      render :impatto, layout: false
    end
    def struttura
      nome = Piano.identificatore!(params[:nome]); tipo = params[:tipo]; id = params[:id]
      raise ArgumentError, 'Conferma obbligatoria' unless params[:conferma] == '1'
      imp = Piano.impatto(Piano.root, nome, tipo, id)
      unless imp['token'] == params[:token]
        flash[:alert] = 'I dati sono cambiati dopo l’analisi. Controlla il progetto e ripeti l’operazione.'
        return redirect_to root_path(piano: nome), status: :see_other
      end
      raise ArgumentError, 'Concludi prima le sessioni attive' if imp['attive'].to_i > 0
      Piano.elimina!(Piano.root, nome, tipo, id, consenti_non_valido: params[:conferma_non_valido] == '1')
      redirect_to(tipo == 'progetto' ? root_path : root_path(piano: nome), status: :see_other)
    end
    def recupera
      Piano.recupera!(Piano.root, params[:chiave]); redirect_to root_path, status: :see_other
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
    def carica_piano
      Piano.new(Piano.root, Piano.identificatore!(params[:piano]))
    end
    def selezione
      piano = carica_piano
      principale = piano.step(params[:step])
      selezionato = params[:sottostep].present? ? principale.progetto_annidato&.step(params[:sottostep]) : principale
      raise ArgumentError, 'Progetto annidato inesistente' unless selezionato
      [piano, selezionato, principale]
    end
    def solo_locale
      head :forbidden unless Rails.env.development? && %w[127.0.0.1 ::1].include?(request.remote_ip) && %w[127.0.0.1 ::1].include?(request.get_header('REMOTE_ADDR'))
    end
  end
end

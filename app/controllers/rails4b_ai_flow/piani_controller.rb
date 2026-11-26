module Rails4bAiFlow
  class PianiController < ActionController::Base
    protect_from_forgery with: :exception
    before_action :solo_locale
    around_action :blocco_scrittura, except: :index
    rescue_from ArgumentError, Psych::Exception, KeyError, Errno::ENOENT do |e|
      render plain: e.message, status: :unprocessable_entity
    end
    def index
      @piani = Piano.elenco
      @bozze = Piano.bozze(Piano.root)
      @bozza = params[:bozza].presence
      @prompt_bozza = Piano.prompt_bozza(Piano.root, @bozza) if @bozza
      @piano = Piano.new(Piano.root, params[:piano]) if params[:piano].present?
      @step = @piano.step(params[:step]) if @piano && params[:step].present?
      @fase = params[:fase].presence
      unless Piano::FASI.include?(@fase)
        @fase = @step && ( @step.sessione_aperta&.fetch('fase') || Piano::FASI.find { |f| !@step.ok?(f) } )
      end
      render :index, layout: false
    end
    def bozza
      nome = Piano.crea_bozza(Piano.root, params[:titolo], params[:descrizione])
      redirect_to root_path(bozza: nome), status: :see_other
    end
    def importa
      file = params[:file] || raise(ArgumentError, 'Seleziona un YAML')
      raise ArgumentError, 'Estensione non valida' unless File.extname(file.original_filename) == '.yml'
      piano = Piano.importa(Piano.root, File.basename(file.original_filename, '.yml'), file.read(1_000_001))
      redirect_to root_path(piano: piano.nome), status: :see_other
    end
    def genera
      piano = Piano.new(Piano.root, params[:piano]); piano.genera!
      redirect_to root_path(piano: piano.nome), status: :see_other
    end
    def salva
      piano, step = selezione
      step.salva_documento!(params[:fase], params[:testo].to_s)
      redirect_to root_path(piano: piano.nome, step: step.id, fase: params[:fase]), status: :see_other
    end
    def conferma
      piano, step = selezione
      fase = params[:fase]
      step.conferma!(fase, note: params[:note].to_s)
      prossimo = Piano::FASI[Piano::FASI.index(fase)+1]
      redirect_to root_path(piano: piano.nome, step: step.id, fase: prossimo), status: :see_other
    end
    def stato
      piano, step = selezione
      step.aggiorna_stato!(params[:fase], params[:stato])
      redirect_to root_path(piano: piano.nome, step: step.id, fase: params[:fase]), status: :see_other
    end
    def sessione
      piano, step = selezione
      fase = params[:fase]
      case params[:operazione]
      when 'avvia' then step.avvia!(fase, modello: params[:modello])
      when 'pausa' then step.termina!(fase, note: params[:note])
      when 'correggi' then step.correggi_sessione!(fase, params[:indice], inizio: params[:inizio], fine: params[:fine], note: params[:note])
      else raise ArgumentError, 'Operazione non valida'
      end
      redirect_to root_path(piano: piano.nome, step: step.id, fase: fase), status: :see_other
    end
    private
    def blocco_scrittura(&block)
      Piano.con_blocco(Piano.root, &block)
    end
    def selezione
      piano = Piano.new(Piano.root, params[:piano]); [piano, piano.step(params[:step])]
    end
    def solo_locale
      head :forbidden unless Rails.env.development? && %w[127.0.0.1 ::1].include?(request.remote_ip) && %w[127.0.0.1 ::1].include?(request.get_header('REMOTE_ADDR'))
    end
  end
end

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
      @bozze = @bozze.sort_by { |nome| [@avanzamenti.fetch(nome).priorita, @avanzamenti.fetch(nome).titolo.downcase] }
      @conteggi_schede = @bozze.each_with_object(Hash.new(0)) { |nome, conteggi| conteggi[@avanzamenti.fetch(nome).categoria] += 1 }
      @bozze = @bozze.select { |nome| @avanzamenti.fetch(nome).categoria == @scheda }
      if @bozza && params[:riprendi] == '1'
        return redirect_to root_path(@avanzamenti.fetch(@bozza) { raise ArgumentError, "Progetto inesistente" }.destinazione)
      end
      @prompt_bozza = Piano.prompt_bozza(Piano.root, @bozza) if @bozza
      @collegato = @bozza && File.file?(Piano.piano_path(Piano.root,@bozza))
      @testo_bozza = File.read(Piano.bozza_path(Piano.root,@bozza)) if @bozza
      @piano = Piano.new(Piano.root, params[:piano]) if params[:piano].present?
      if @piano && !@piano.dati['bozza_impronta']
        return redirect_to root_path(bozza:@piano.nome,vista: 'yaml')
      end
      if @piano
        @step = if params[:step].present?
          @piano.step(params[:step])
        else
          @piano.steps.find(&:sessione_aperta) ||
            @piano.steps.find { |step| step.completate < Piano::FASI.size } ||
            @piano.steps.first
        end
      end
      @fase = params[:fase].presence
      unless Piano::FASI.include?(@fase)
        @fase = @step && ( @step.sessione_aperta&.fetch('fase') || Piano::FASI.find { |f| !@step.ok?(f) } )
      end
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
        piano.dati['steps'].each { |s| s.merge!('stato'=>{},'impronte'=>{},'lavorazione'=>{},'sessioni'=>[],'tempo_precedente_minuti'=>0,'tempo_impiegato'=>0,'storico_approvazioni'=>[]) }
        piano.dati['bozza'] = 'bozze/'+nome+'.md'
        piano.dati['bozza_impronta'] = Digest::SHA256.file(Piano.bozza_path(Piano.root,nome)).hexdigest
        piano.salva!
      end
      redirect_to root_path(piano: piano.nome), status: :see_other
    end
    def genera
      piano = Piano.new(Piano.root, params[:piano]); piano.genera!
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
        step.conferma!('pianificazione')
        indice = piano.steps.index { |item| item.id == step.id }
        prossimo = piano.steps.drop(indice + 1).find { |item| !item.ok?('pianificazione') }
        anchor = "step-yaml-#{prossimo.id}" if prossimo
      when 'modifica'
        piano.modifica_step!(step.id, titolo: params[:titolo], descrizione: params[:descrizione], stima_minuti: params[:stima_minuti])
        anchor = "step-yaml-#{step.id}"
      else
        raise ArgumentError, 'Operazione non valida'
      end
      redirect_to root_path(bozza:nome, vista:'yaml', anchor:anchor), status: :see_other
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
      redirect_to root_path(prossimo ? {piano: piano.nome, step: step.id, fase: prossimo} : Avanzamento.new(Piano.root,piano.nome).destinazione), status: :see_other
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
        Piano.elimina!(Piano.root,nome,tipo,id, consenti_non_valido: params[:conferma_non_valido] == '1')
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
        elsif File.file?(Piano.piano_path(Piano.root,nome)) && !(op == 'bozza') then root_path(piano:nome)
        else root_path(bozza:nome,riprendi:1) end
      redirect_to dest, status: :see_other
    end
    def recupera
      Piano.recupera!(Piano.root,params[:chiave]); redirect_to root_path, status: :see_other
    end
    private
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

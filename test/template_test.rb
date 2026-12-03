require 'minitest/autorun'
require 'erb'
class TemplateTest < Minitest::Test
  def test_ruby_syntax_of_template
    Dir.glob(File.expand_path('../app/views/**/*.erb', __dir__)).each do |path|
    template = File.read(path, encoding: 'UTF-8')
    # Rails capture helpers accept output blocks; standard ERB doesn't.
    # Convert only those block openers to code tags for the syntax check.
    template = template.gsub(/<%=\s*(form_with\b[^%]*?\bdo\s*\|\w+\|)\s*%>/, '<% \1 %>')
    RubyVM::InstructionSequence.compile(ERB.new(template).src)
    assert true
    end
  end

  def test_revisione_avanza_e_scorre_al_prossimo_step_da_approvare
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'index > corrente && !esaminati.has(item.dataset.stepId)'
    assert_includes template, "if (prossimo >= 0) corrente = prossimo;"
    assert_includes template, "cards[corrente].scrollIntoView({behavior: 'smooth', block: 'center'})"
  end

  def test_modifica_step_sostituisce_la_card_e_annulla_ripristina_i_valori
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'data-yaml-edit'
    assert_includes template, 'vista.hidden = true;'
    assert_includes template, 'form.reset();'
    assert_includes template, 'vista.hidden = false;'
  end

  def test_card_step_espone_un_ancora_stabile
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, %q(id="step-yaml-<%= step['id'] %>")
    assert_includes template, '.plan-step:target'
  end

  def test_testata_piano_mostra_titolo_e_descrizione_una_sola_volta
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_equal 1, template.scan('<span><%= progetto.titolo %></span>').size
    assert_equal 1, template.scan('simple_format(descrizione_progetto)').size
    refute_includes template, '<div class="plan-overview">'
  end

  def test_piano_mostra_il_percorso_del_file_invece_del_dump_yaml
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'value="docs_rails4b/piani/<%= candidato.nome %>.yml"'
    assert_includes template, 'data-copy="percorso-piano"'
    refute_includes template, '<summary>Mostra YAML originale</summary>'
  end

  def test_azione_di_ricarica_chiarisce_che_legge_le_modifiche_al_file
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'Ricarica piano YAML dopo modifiche al file'
    refute_includes template, 'Aggiorna dopo il lavoro AI'
  end

  def test_piano_usa_timeline_e_mostra_un_solo_dettaglio_step
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'data-step-timeline'
    assert_includes template, '<div class="step-timeline-track">'
    assert_includes template, '.step-timeline-track:before'
    assert_includes template, 'flex-wrap:nowrap'
    assert_includes template, 'grid-template-rows:36px minmax(32px,auto)'
    assert_includes template, 'align-items:flex-start'
    assert_includes template, '.step-timeline-item:focus-visible .step-timeline-number'
    refute_includes template, '<span class="step-timeline-progress">'
    assert_includes template, 'data-step-target="dettaglio-step-<%= s.id %>"'
    assert_includes template, 'data-step-detail'
    assert_includes template, "steps_piano.find(&:sessione_aperta)"
    assert_includes template, "dettaglio.hidden = dettaglio.id !== pulsante.dataset.stepTarget"
    refute_includes template, '<table><thead><tr><th>Step</th><th>Fasi</th><th>Tempo</th>'
  end

  def test_apri_step_usa_la_destinazione_del_progetto_collegato
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, "root_path(s.destinazione)"
  end

  def test_step_chiede_se_essere_implementato_o_trasformato_in_progetto
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')
    modalita = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/_modalita_step.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, "titolo_modalita = @step.modalita ? 'Modalità di lavoro' : 'Scelta modalità'"
    assert_includes template, 'data-crumb="a <%= titolo_modalita %>"'
    assert_includes template, "render 'modalita_step'"
    assert_includes modalita, 'Implementazione diretta'
    assert_includes modalita, '<h3>Progetto</h3>'
    assert_includes modalita, 'Apri e controlla il progetto nella fase b.'
    assert_includes modalita, "modalita_path(piano:piano_modalita.nome, step:step_modalita.id, modalita:'implementazione'"
  end

  def test_scelta_scala_le_lettere_delle_fasi_dello_step
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'data-crumb="a <%= titolo_modalita %>"'
    assert_includes template, 'data-crumb="b Progetto collegato"'
    workflow = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/_workflow_implementazione.html.erb', __dir__), encoding: 'UTF-8')
    assert_includes workflow, 'data-crumb="b Analisi"'
    assert_includes workflow, 'data-crumb="c Processo di implementazione"'
    assert_includes workflow, 'data-crumb="d Revisione"'
    assert_includes workflow, 'data-crumb="e Verifica implementazione"'
    assert_includes template, "'commit_push'=>['f','Commit e push']"
    assert_includes template, "'deploy'=>['g','Deploy']"
    assert_includes template, 'data-crumb="h Concluso"'
    assert_includes template, "'commit_push'=>['c','Commit e push']"
    assert_includes template, "'deploy'=>['d','Deploy']"
    assert_includes template, 'data-crumb="e Concluso"'
  end

  def test_fasi_hanno_anchor_e_breadcrumb_sticky_cliccabile
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    %w[fase-a-scelta].each do |id|
      assert_includes template, %(id="#{id}")
    end
    workflow = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/_workflow_implementazione.html.erb', __dir__), encoding: 'UTF-8')
    %w[b-analisi c-processo d-revisione e-verifica].each { |id| assert_includes workflow, "#{id}\"" }
    assert_includes template, '<a class="crumb-fase" data-crumb-fase hidden></a>'
    assert_includes template, "window.location.hash.startsWith('#fase-')"
    assert_includes template, "breadcrumbSticky?.classList.toggle('is-sticky'"
    assert_includes template, '.breadcrumb-sticky.is-sticky'
  end

  def test_scelta_progetto_puo_tornare_all_implementazione
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/_modalita_step.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'Elimina progetto e passa a implementazione'
    assert_includes template, "f.hidden_field :modalita, value:'implementazione'"
    assert_includes template, 'Sposta nel cestino il progetto collegato e gli eventuali discendenti.'
    assert_includes template, "return window.confirm('Eliminare il progetto collegato e gli eventuali discendenti?"
  end

  def test_panoramica_mostra_il_workflow_dello_step_delegato
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, '<% elsif s.progetto? %>'
    assert_includes template, 'class="delegated-step-flow"'
    assert_includes template, "render 'modalita_step', step:s"
    assert_includes template, "'commit_push'=>['c','Commit e push']"
    assert_includes template, "ritorno:'piano'"
    assert_includes template, '<span class="num">e</span><span class="phase-title">Concluso</span>'
    assert_includes template, "root_path(bozza:s.nome_progetto_collegato, vista:'yaml')"
    refute_includes template, 'Progetto collegato: <%= link_to s.progetto_collegato'
  end

  def test_azione_dello_step_rispecchia_la_modalita
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')
    modalita = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/_modalita_step.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, '<% if !s.modalita %>'
    assert_includes template, "render 'modalita_step', step:s"
    assert_includes modalita, "button_to 'Scegli implementazione'"
    assert_includes modalita, "button_to 'Passa a progetto'"
    assert_includes template, '<% elsif s.progetto? %>'
    workflow = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/_workflow_implementazione.html.erb', __dir__), encoding: 'UTF-8')
    assert_includes workflow, '<span class="phase-title">Processo di implementazione</span>'
    refute_includes template, "else 'Apri step →'"
  end

  def test_rilascio_globale_compare_solo_dopo_tutti_gli_step
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')
    controller = File.read(File.expand_path('../app/controllers/rails4b_ai_flow/piani_controller.rb', __dir__), encoding: 'UTF-8')

    assert_includes template, '<% if @piano.steps.all?(&:completato?) %>'
    assert_includes controller, "raise ArgumentError, 'Completa prima tutti gli step'"
  end

  def test_show_step_include_la_timeline_con_link_diretti
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'href="<%= root_path(piano:@piano.nome,step:s.id) %>"'
    assert_includes template, '<% if @step.id == s.id %>aria-current="step"<% end %>'
    assert_includes template, '.step-timeline-item[aria-current=step]'
  end

  def test_numerazione_di_step_e_fasi_e_gerarchica
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    refute_includes template, "link_to '4 · Pianificazione'"
    assert_includes template, %q(link_to "4.#{indice_step} · #{@step.dati['titolo']}")
    assert_includes template, 'indice_fase.zero? ? "4.#{indice_step}" : "4.#{indice_step}.#{indice_fase}"'
    assert_includes template, '<span class="step-timeline-number">4.<%= index + 1 %></span>'
    refute_includes template, '<span class="num"><%= i+4 %></span>'
  end

  def test_gerarchia_e_all_inizio_del_percorso_operativo
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')
    briciole = template.index('class="breadcrumb" aria-label="Percorso operativo"')

    refute_includes template, 'project-lineage'
    assert_equal 1, template.scan('class="breadcrumb" aria-label="Percorso operativo"').size
    assert_operator briciole, :<, template.index("link_to '← Progetti', root_path")
    assert_operator template.index("link_to '← Progetti', root_path"), :<, template.index('@gerarchia_progetti.each do |antenato|')
    assert_operator template.index('@gerarchia_progetti.each do |antenato|'), :<, template.index('<span class="crumb-progetto"')
    assert_operator template.index('<span class="crumb-progetto"'), :<, template.index("link_to '1 Bozza'")
    assert_includes template, '<header class="topbar">'
  end

  def test_stato_locale_e_avvisi_sono_nel_footer
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, '<footer class="app-footer">'
    assert_operator template.index('<footer class="app-footer">'), :<, template.index('<small class="app-footer-meta">Locale · docs_rails4b</small>')
    assert_operator template.index('<footer class="app-footer">'), :<, template.index('<p class="flash-alert" role="alert">')
  end

  def test_marchio_mostra_solo_rails4b
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, '<span class="brand">rails4b</span>'
    refute_includes template, '<h1>Rails4Business'
    refute_includes template, '/ Sviluppo'
  end

  def test_breadcrumb_scorre_automaticamente_fino_alla_voce_corrente
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, "document.querySelector('.breadcrumb')"
    assert_includes template, 'breadcrumb.scrollLeft = Math.max'
  end

  def test_stepper_e_titolo_numerato_condividono_la_card_dello_step
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')
    inizio_card = template.index('<section class="step-head">')
    stepper_show = template.index('<nav class="step-timeline" aria-label="Step del piano" data-step-nav>', inizio_card)
    fine_card = template.index('</section>', inizio_card)

    assert_operator inizio_card, :<, stepper_show
    assert_operator stepper_show, :<, fine_card
    assert_includes template, %q(<h2><span class="step-title-number">4.<%= indice_step %></span> · <%= @step.dati['titolo'] %></h2>)
    assert_includes template, 'aria-current="step"'
  end

  def test_testata_progetto_collega_ai_progetti_e_raccoglie_la_descrizione
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, "link_to '← Progetti', root_path"
    assert_includes template, '@gerarchia_progetti.each do |antenato|'
    assert_includes template, "truncate(antenato['titolo'], length: 28, omission: '…')"
    assert_includes template, "title:antenato['titolo']"
    assert_includes template, 'class="project-description-toggle"'
    assert_equal 1, template.scan('markdown(descrizione_progetto)').size
  end

  def test_antenati_visibili_sono_progetti_e_lo_step_rimane_nel_link
    controller = File.read(File.expand_path('../app/controllers/rails4b_ai_flow/piani_controller.rb', __dir__), encoding: 'UTF-8')

    assert_includes controller, "'titolo'=>avanzamento&.titolo || antenato['nome']"
    assert_includes controller, 'anchor:"dettaglio-step-#{antenato[\'step\']}"'
    refute_includes controller, "titolo_step ="
  end

  def test_stepper_centra_il_nodo_selezionato
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'data-step-nav'
    assert_includes template, %q(stepNav?.querySelector('[aria-current="step"]'))
    assert_includes template, "stepCorrente.scrollIntoView({behavior: 'smooth', block: 'nearest', inline: 'center'})"
  end

  def test_testata_affianca_descrizione_e_barra_di_avanzamento
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, '<div class="project-overview-line">'
    assert_includes template, '<div class="project-progress-summary">'
    assert_operator template.index('class="project-description-toggle"'), :<, template.index('<div class="project-progress-summary">')
    assert_includes template, '<div class="project-next"><small>Prossima attività:'
    assert_includes template, '.project-next{display:flex;justify-content:space-between'
    refute_includes template, 'project-title-row'
  end

  def test_metriche_yaml_sono_nell_intestazione_senza_stato_associato
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, '<span class="phase-title">Step proposti</span>'
    assert_includes template, '<small class="phase-summary-metrics">'
    refute_includes template, "'Piano associato'"
    refute_includes template, '<div class="plan-metrics">'
  end

  def test_descrizione_si_apre_sotto_senza_nascondere_la_barra
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'aria-controls="project-description-content"'
    assert_includes template, 'id="project-description-content"'
    assert_includes template, 'descrizioneContent.hidden = aperta'
    assert_includes template, '.project-overview-line{display:flex;align-items:center'
  end

  def test_percorso_operativo_sta_tra_card_progetto_e_card_step
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    card_progetto = template.index('<section class="project-head">')
    percorso = template.index('class="breadcrumb" aria-label="Percorso operativo"')
    card_step = template.index('<section class="step-head">')
    assert_operator card_progetto, :<, percorso
    assert_operator percorso, :<, card_step
    refute_includes template, 'project-head-with-step'
    refute_includes template, 'step-head-merged'
  end

  def test_breadcrumb_della_bozza_mostra_il_passaggio_al_prompt
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')
    riga_prompt = template.lines.find { |line| line.include?("link_to '2 Prompt'") }

    refute_nil riga_prompt
    refute_includes riga_prompt, "if @vista != 'bozza'"
    assert_includes riga_prompt, "root_path({bozza:@bozza,vista:'prompt'}"
  end

  def test_breadcrumb_della_panoramica_indica_il_prossimo_passo
    template = File.read(File.expand_path('../app/views/rails4b_ai_flow/piani/index.html.erb', __dir__), encoding: 'UTF-8')

    assert_includes template, 'data-overview-step-crumb'
    assert_includes template, 'data-overview-next-crumb'
    assert_includes template, 'data-next-phase-id="<%= prossimo_id %>"'
    assert_includes template, "'b Implementazione'"
    assert_includes template, "'b Progetto collegato'"
    assert_includes template, 'nextCrumb.textContent = `Prossimo: ${dettaglio.dataset.nextPhaseLabel} →`'
    assert_includes template, "fase.open = true"
    assert_includes template, "faseDaHash?.closest('[data-step-detail]')"
  end
end

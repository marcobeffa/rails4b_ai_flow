require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
require_relative '../app/models/rails4b_ai_flow/step'
require_relative '../app/models/rails4b_ai_flow/avanzamento'

class DestinazioneStepTest < Minitest::Test
  def crea_piano(root, nome, steps)
    Rails4bAiFlow::Piano.scrivi(
      Rails4bAiFlow::Piano.bozza_path(root, nome),
      "# #{nome}\n"
    )
    piano = Rails4bAiFlow::Piano.importa(
      root,
      nome,
      YAML.dump('titolo' => nome, 'steps' => steps)
    )
    piano.steps.each do |s|
      Rails4bAiFlow::Piano.scrivi(s.documento_path('analisi'), "# Analisi\n")
      s.conferma_analisi!
    end
    piano
  end

  def step(id, titolo)
    {'id' => id, 'titolo' => titolo, 'descrizione' => titolo, 'stima_minuti' => 10}
  end

  def test_step_senza_progetto_apre_il_proprio_motore
    Dir.mktmpdir do |root|
      padre = crea_piano(root, 'padre', [step('01_padre', 'Padre')])

      assert_equal({piano: 'padre', step: '01_padre'}, padre.step('01_padre').destinazione)
    end
  end

  def test_step_con_progetto_apre_il_piano_figlio_sullo_step_corrente
    Dir.mktmpdir do |root|
      padre = crea_piano(root, 'padre', [step('01_padre', 'Padre')])
      crea_piano(root, 'figlio', [step('01_struttura_cartelle', 'Struttura'), step('02_altro', 'Altro')])
      step_padre = padre.step('01_padre')
      step_padre.dati['progetto_collegato'] = 'bozze/figlio.md'
      padre.salva!

      assert_equal(
        {piano: 'figlio', anchor: 'dettaglio-step-01_struttura_cartelle'},
        Rails4bAiFlow::Piano.new(root, 'padre').step('01_padre').destinazione
      )
    end
  end

  def test_progetto_figlio_senza_piano_prosegue_dal_prompt
    Dir.mktmpdir do |root|
      padre = crea_piano(root, 'padre', [step('01_padre', 'Padre')])
      Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.bozza_path(root, 'figlio'), "# Figlio\n")
      step_padre = padre.step('01_padre')
      step_padre.dati['progetto_collegato'] = 'bozze/figlio.md'
      padre.salva!

      assert_equal(
        {bozza: 'figlio', vista: 'prompt'},
        Rails4bAiFlow::Piano.new(root, 'padre').step('01_padre').destinazione
      )
    end
  end

  def test_modalita_e_una_scelta_persistente
    Dir.mktmpdir do |root|
      piano = crea_piano(root, 'padre', [step('01', 'Scelta')])
      scelta = piano.step('01')
      assert_nil scelta.modalita

      scelta.scegli_modalita!('implementazione')
      assert_equal 'implementazione_completa', Rails4bAiFlow::Piano.new(root, 'padre').step('01').modalita
      scelta.scegli_modalita!('implementazione_breve')
      assert_equal 'implementazione_breve', scelta.modalita
    end
  end

  def test_creazione_del_figlio_trasforma_lo_step_in_progetto
    Dir.mktmpdir do |root|
      piano = crea_piano(root, 'padre', [step('01', 'Nuovo progetto')])
      nome_figlio = piano.step('01').crea_progetto!
      trasformato = Rails4bAiFlow::Piano.new(root, 'padre').step('01')

      assert_equal 'progetto', trasformato.modalita
      assert_equal nome_figlio, trasformato.nome_progetto_collegato
      assert File.file?(Rails4bAiFlow::Piano.bozza_path(root, nome_figlio))
    end
  end

  def test_scelta_puo_passare_da_implementazione_a_progetto_prima_del_lavoro
    Dir.mktmpdir do |root|
      piano = crea_piano(root, 'padre', [step('01', 'Nuovo progetto')])
      scelta = piano.step('01')
      scelta.scegli_modalita!('implementazione')
      scelta.crea_progetto!

      assert Rails4bAiFlow::Piano.new(root, 'padre').step('01').progetto?
    end
  end

  def test_cambio_a_progetto_archivia_la_lavorazione_diretta_confermata
    Dir.mktmpdir do |root|
      piano = crea_piano(root, 'padre', [step('01', 'Cambio')])
      scelta = piano.step('01')
      scelta.approva!
      scelta.scegli_modalita!('implementazione')
      scelta.aggiorna!(stato:'implementato', note:'Lavoro precedente')

      assert_raises(ArgumentError) { scelta.crea_progetto! }
      scelta.crea_progetto!(forza:true)
      ricaricato = Rails4bAiFlow::Piano.new(root, 'padre').step('01')
      assert ricaricato.progetto?
      assert_equal 'da_fare', ricaricato.stato
      assert_equal 'Lavoro precedente', ricaricato.dati.dig('storico_modalita', 0, 'note')
    end
  end

  def test_ritorno_a_implementazione_sposta_il_figlio_nel_cestino
    Dir.mktmpdir do |root|
      piano = crea_piano(root, 'padre', [step('01', 'Nuovo progetto')])
      trasformato = piano.step('01')
      nome_figlio = trasformato.crea_progetto!
      trasformato.ritorna_a_implementazione!
      ricaricato = Rails4bAiFlow::Piano.new(root, 'padre').step('01')

      assert ricaricato.implementazione?
      assert_nil ricaricato.progetto_collegato
      refute File.exist?(Rails4bAiFlow::Piano.bozza_path(root, nome_figlio))
      refute_empty Rails4bAiFlow::Piano.cestino(root)
    end
  end

  def test_step_delegato_si_conclude_dopo_figlio_commit_e_deploy
    Dir.mktmpdir do |root|
      padre = crea_piano(root, 'padre', [step('01', 'Delegato')])
      step_padre = padre.step('01')
      nome_figlio = step_padre.crea_progetto!
      figlio = crea_piano(root, nome_figlio, [step('01_figlio', 'Lavoro')])
      lavoro = figlio.step('01_figlio')
      lavoro.approva!
      lavoro.scegli_modalita!('implementazione_breve')
      lavoro.conferma_breve!
      lavoro.scegli_rilascio!('piano')
      lavoro.concludi!
      figlio.aggiorna_chiusura!('commit_push', true)
      figlio.aggiorna_chiusura!('deploy', true)

      step_padre = Rails4bAiFlow::Piano.new(root, 'padre').step('01')
      assert step_padre.progetto_completato?
      refute step_padre.completato?
      assert step_padre.pronto_per_conclusione?
      step_padre.concludi!
      assert step_padre.completato?
    end
  end
end

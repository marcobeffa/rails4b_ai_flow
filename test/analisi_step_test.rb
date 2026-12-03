require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
require_relative '../app/models/rails4b_ai_flow/step'

class AnalisiStepTest < Minitest::Test
  def step(dir)
    Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.bozza_path(dir, 'demo'), "# Demo\n")
    Rails4bAiFlow::Piano.importa(dir, 'demo', "titolo: Demo\nsteps:\n  - id: '01'\n    titolo: Base\n")
    s = Rails4bAiFlow::Piano.new(dir, 'demo').step('01')
    Rails4bAiFlow::Piano.scrivi(s.documento_path('analisi'), "# Analisi\n")
    s.conferma_analisi!
    s.scegli_modalita!('implementazione')
    s
  end

  def test_prompt_indica_il_file_di_analisi
    Dir.mktmpdir do |dir|
      s = step(dir)
      processo = 'docs_rails4b/piani/demo/01/piano_di_implementazione_dello_step.md'
      analisi = 'docs_rails4b/piani/demo/01/analisi_dello_step.md'
      verifica = 'docs_rails4b/piani/demo/01/verifica_implementazione.md'
      assert_equal processo, s.documento_relativo('processo')
      assert_includes s.prompt('analisi'), "Salva esclusivamente in #{analisi}"
      assert_includes s.prompt('analisi'), 'fai poche domande mirate all\'utente e fermati'
      assert_includes s.prompt('implementazione'), processo
      assert_includes s.prompt('revisione'), "Salva esclusivamente in #{verifica}"
    end
  end

  def test_modifiche_ai_documenti_invalidano_le_conferme
    Dir.mktmpdir do |dir|
      s = step(dir)
      refute s.documento?('processo')
      assert_raises(ArgumentError) { s.conferma_implementazione! }
      assert_raises(ArgumentError) { s.salva_processo!("  \n") }
      s.salva_processo!("# Processo\r\n\r\nFile coinvolti")
      assert_equal "# Processo\n\nFile coinvolti\n", s.documento('processo')
      refute s.piano_implementazione_approvato?
      s.approva_piano_implementazione!
      s.conferma_implementazione!
      assert s.processo_confermato?
      assert s.implementato?
      Rails4bAiFlow::Piano.scrivi(s.documento_path('verifica'), "# Verifica\n\nTutto bene\n")
      s.approva_verifica!
      assert s.verifica_approvata?
      assert s.verificato?
      File.write(s.documento_path('verifica'), "# Verifica cambiata\n")
      refute Rails4bAiFlow::Piano.new(dir, 'demo').step('01').verifica_approvata?
      s.salva_processo!("# Processo cambiato")
      s = Rails4bAiFlow::Piano.new(dir, 'demo').step('01')
      refute s.piano_implementazione_approvato?
      refute s.processo_confermato?
      refute s.verifica_approvata?
      assert_equal 'da_fare', s.stato
    end
  end

  def test_conclusione_esplicita_con_rilascio_al_piano_e_riapertura
    Dir.mktmpdir do |dir|
      s = step(dir)
      s.salva_processo!('# Processo')
      s.approva_piano_implementazione!
      s.conferma_implementazione!
      Rails4bAiFlow::Piano.scrivi(s.documento_path('verifica'), "# Verifica\n")
      s.approva_verifica!
      refute s.completato?
      s.scegli_rilascio!('piano')
      assert s.pronto_per_conclusione?
      refute s.completato?
      s.concludi!
      assert s.concluso_il
      assert s.completato?
      s.riapri!
      refute s.concluso?
      refute s.completato?
    end
  end

  def test_sequenza_breve_verifica_e_rimanda_il_rilascio_al_piano
    Dir.mktmpdir do |dir|
      s = step(dir)
      s.scegli_modalita!('implementazione_breve')
      s.conferma_breve!
      assert s.breve_verificata?
      assert_equal 'piano', s.rilascio_modalita
      assert s.pronto_per_conclusione?
      s.concludi!
      assert s.completato?
    end
  end

  def test_modifica_analisi_richiede_nuova_lettura_e_scelta_esplicita
    Dir.mktmpdir do |dir|
      s = step(dir)
      assert s.analisi_letta?
      assert s.modalita_confermata?
      Rails4bAiFlow::Piano.scrivi(s.documento_path('analisi'), "# Analisi aggiornata\n")
      s = Rails4bAiFlow::Piano.new(dir, 'demo').step('01')
      refute s.analisi_letta?
      refute s.modalita_confermata?
      assert_equal 'implementazione_completa', s.modalita
      s.conferma_analisi!
      refute s.modalita_confermata?
      s.scegli_modalita!('implementazione_completa')
      assert s.modalita_confermata?
    end
  end

  def test_editor_salva_analisi_e_invalida_le_conferme
    Dir.mktmpdir do |dir|
      s = step(dir)
      assert_raises(ArgumentError) { s.salva_analisi!(" \n") }
      s.salva_analisi!("# Nuova analisi\r\n\r\nDettagli")
      assert_equal "# Nuova analisi\n\nDettagli\n", s.documento('analisi')
      refute s.analisi_letta?
      refute s.modalita_confermata?
    end
  end

  def test_segnala_prompt_personalizzati_senza_documento_atteso
    Dir.mktmpdir do |dir|
      s = step(dir)
      assert_nil s.prompt_senza_documento('revisione')
      assert_nil s.prompt_senza_documento('implementazione')
      assert_nil s.prompt_senza_documento('analisi')
      File.write(File.join(dir, 'prompts.yml'), "revisione: Segnala errori.\nimplementazione: Implementa lo step.\n")
      assert_equal 'docs_rails4b/piani/demo/01/verifica_implementazione.md', s.prompt_senza_documento('revisione')
      assert_equal 'docs_rails4b/piani/demo/01/piano_di_implementazione_dello_step.md', s.prompt_senza_documento('implementazione')
      File.write(File.join(dir, 'prompts.yml'), "revisione: Salva in %{verifica}.\n")
      assert_nil s.prompt_senza_documento('revisione')
    end
  end
end

require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
class BozzaTest < Minitest::Test
  def test_proposta_yaml_resta_non_approvata_fino_alla_revisione
    Dir.mktmpdir do |root|
      p = Rails4bAiFlow::Piano
      nome = p.crea_bozza(root, 'Piano demo', 'Richiesta')
      yaml = "titolo: Piano demo\ndescrizione: Richiesta\nsteps:\n - id: '01'\n   titolo: Uno\n   stato:\n     implementazione: true\n"
      proposta = p.salva_proposta!(root,nome,yaml)

      assert_equal 'Piano demo', proposta.dati['titolo']
      assert_equal 'Richiesta', proposta.dati['descrizione']
      assert_equal ['01'], proposta.steps.map(&:id)
      refute proposta.dati.key?('bozza_impronta')
      refute_match(/stato:/, File.read(proposta.path))
      assert_raises(ArgumentError) { p.salva_proposta!(root,nome,yaml) }
    end
  end

  def test_creazione_e_prompt
    Dir.mktmpdir do |root|
      p = Rails4bAiFlow::Piano
      nome = p.crea_bozza(root, 'Gestione attività', 'Descrizione')
      assert_match(/gestione_attivita$/, nome)
      assert_includes File.read(File.join(root, 'bozze', nome+'.md')), 'Descrizione'
      assert_equal [nome], p.bozze(root)
      assert_empty p.elenco(root)
      assert_includes p.prompt_bozza(root,nome), "docs_rails4b/piani/#{nome}.yml"
      assert_includes p.prompt_bozza(root,nome), "docs_rails4b/bozze/#{nome}.md"
      assert_includes p.prompt_bozza(root,nome), 'La bozza è la fonte di verità'
      assert_includes p.prompt_bozza(root,nome), 'copia il titolo esattamente'
      assert_includes p.prompt_bozza(root,nome), 'Non inventare dettagli mancanti'
      refute_equal nome,p.crea_bozza(root,'Gestione attività','Seconda')
      assert_raises(ArgumentError){p.crea_bozza(root,'','x')}
      assert_raises(ArgumentError){p.prompt_bozza(root,'../x')}
      File.write(File.join(root,'prompts.yml'), "progettazione: esempio\n")
      assert_includes p.prompt_bozza(root,nome), 'Non impostare approvazioni'
    end
  end
end

require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
class BozzaTest < Minitest::Test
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
      refute_equal nome,p.crea_bozza(root,'Gestione attività','Seconda')
      assert_raises(ArgumentError){p.crea_bozza(root,'','x')}
      assert_raises(ArgumentError){p.prompt_bozza(root,'../x')}
      File.write(File.join(root,'prompts.yml'), "progettazione: esempio\n")
      assert_includes p.prompt_bozza(root,nome), 'Non impostare approvazioni'
    end
  end
end

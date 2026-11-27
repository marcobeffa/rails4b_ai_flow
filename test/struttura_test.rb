require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
require_relative '../app/models/rails4b_ai_flow/step'
class StrutturaTest < Minitest::Test
  P = Rails4bAiFlow::Piano
  def setup
    @root = Dir.mktmpdir
    @yaml = "titolo: Demo\ndescrizione: Base\nsteps:\n  - id: '01'\n    titolo: Uno\n  - id: '02'\n    titolo: Due\n"
  end
  def teardown; FileUtils.remove_entry(@root); end
  def piano
    P.scrivi(P.bozza_path(@root,'demo'),'# Demo')
    P.importa(@root,'demo',@yaml)
  end
  def test_eliminazione_bozza_senza_piano
    path = P.bozza_path(@root, 'solo_bozza')
    P.scrivi(path, '# Solo bozza')
    impatto = P.impatto(@root, 'solo_bozza', 'bozza')
    assert_equal 0, impatto['step']
    assert_equal 0, impatto['attive']
    assert File.file?(path), 'Analisi non deve eliminare'
    key = P.elimina!(@root, 'solo_bozza', 'bozza')
    refute File.exist?(path)
    assert_equal 'bozza', P.cestino(@root).first.last['tipo']
    P.recupera!(@root, key)
    assert_equal '# Solo bozza', File.read(path)
    assert_empty P.cestino(@root)
  end
  def test_bozza_obbligatoria_e_cascata
    assert_raises(ArgumentError) { P.importa(@root,'demo',@yaml) }
    p = piano; s = p.step('01'); s.conferma!('pianificazione'); s.conferma!('progettazione')
    assert p.bozza_coerente?
    key = P.elimina!(@root,'demo','piano')
    assert File.file?(P.bozza_path(@root,'demo')); refute File.exist?(p.path)
    P.recupera!(@root,key)
    assert P.new(@root,'demo').step('01').ok?('progettazione')
    key = P.elimina!(@root,'demo','bozza'); refute File.exist?(P.bozza_path(@root,'demo')); refute File.exist?(p.path)
    P.recupera!(@root,key); assert File.exist?(p.path); assert File.exist?(P.bozza_path(@root,'demo'))
    assert_empty P.cestino(@root)
  end
  def test_step_modifiche_e_recupero
    p = piano; s = p.step('01'); t = Time.now-600
    s.avvia!('pianificazione',ora:t); s.conferma!('pianificazione',ora:t+300); s.conferma!('progettazione')
    doc = s.documento('progettazione')
    p.modifica!(titolo:'Nuovo',descrizione:'Base',elenco:[{'id'=>'02','titolo'=>'Due'},{'id'=>'01','titolo'=>'Uno'},{'id'=>'03','titolo'=>'Tre'}])
    assert_equal %w[02 01 03],p.steps.map(&:id); assert_equal 5,p.step('01').minuti_totali
    refute p.step('01').ok?('progettazione'); assert_equal 2,p.step('01').dati['storico_approvazioni'].size
    assert_equal doc,p.step('01').documento('progettazione'); assert File.exist?(p.step('03').path('deploy'))
    key = P.elimina!(@root,'demo','step','01'); refute File.exist?(s.path('progettazione'))
    P.recupera!(@root,key); p=P.new(@root,'demo'); assert_equal 5,p.step('01').minuti_totali; assert_equal doc,p.step('01').documento('progettazione')
  end
  def test_migrazione_e_conflitto
    File.write(File.join(@root,'demo.yml'),@yaml); FileUtils.mkdir_p(File.join(@root,'demo','01'))
    File.write(File.join(@root,'demo','01','progettazione.md'),'# Esistente')
    P.migra!(@root); P.migra!(@root)
    p=P.new(@root,'demo'); assert_equal '# Esistente',p.step('01').documento('progettazione'); assert p.bozza_coerente?; assert_empty P.legacy(@root)
    File.write(File.join(@root,'demo.yml'),@yaml); assert_raises(ArgumentError){P.migra!(@root)}; assert File.exist?(File.join(@root,'demo.yml'))
  end
  def test_impatto_e_sessione
    p=piano; s=p.step('01'); before=P.impatto(@root,'demo','piano')['token']; s.avvia!('pianificazione')
    assert_equal 1,P.impatto(@root,'demo','piano')['attive']; refute_equal before,P.impatto(@root,'demo','piano')['token']
    assert_raises(ArgumentError){P.elimina!(@root,'demo','piano')}
    s.termina!('pianificazione'); P.salva_bozza!(@root,'demo','# Cambiata'); refute p.bozza_coerente?
    assert_raises(ArgumentError){s.conferma!('pianificazione')}; p.riconferma_bozza!; assert p.bozza_coerente?
  end
end

require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
require_relative '../app/models/rails4b_ai_flow/step'
require_relative '../app/models/rails4b_ai_flow/avanzamento'
class AvanzamentoTest < Minitest::Test
  P = Rails4bAiFlow::Piano
  A = Rails4bAiFlow::Avanzamento
  def setup
    @root = Dir.mktmpdir
    P.scrivi(P.bozza_path(@root,'demo'),'# Demo')
    @yaml = "titolo: Demo\nsteps:\n  - id: '01'\n    titolo: Uno\n"
  end
  def teardown; FileUtils.remove_entry(@root); end
  def a; A.new(@root,'demo'); end
  def test_progetto_derivato_dalla_bozza
    nome = P.crea_bozza(@root, 'Titolo progetto', 'Descrizione')
    assert_equal 'Titolo progetto', A.new(@root,nome).titolo
    assert_equal({bozza:nome,vista:'prompt'}, A.new(@root,nome).destinazione)
    assert_equal 'progetti', A.new(@root,nome).percorso.first['id']
    P.importa(@root,nome,@yaml)
    assert_equal 'Titolo progetto', A.new(@root,nome).titolo
    P.salva_bozza!(@root,nome,"# Titolo modificato\n\nDescrizione")
    assert_equal 'Titolo modificato', A.new(@root,nome).titolo
    assert File.file?(P.piano_path(@root,nome))
    assert_equal 'yaml', A.new(@root,nome).destinazione[:vista]
    key = P.elimina!(@root,nome,'bozza')
    refute_includes P.bozze(@root), nome
    refute File.exist?(P.piano_path(@root,nome))
    P.recupera!(@root,key)
    assert_equal 'Titolo modificato', A.new(@root,nome).titolo
    assert File.file?(P.piano_path(@root,nome))
  end
  def test_bozza_e_yaml
    assert_equal({bozza:'demo',vista:'prompt'}, a.destinazione)
    assert_equal 'Pronto per il prompt', a.stato
    assert_equal 'da_realizzare', a.categoria
    assert_equal 1, a.priorita
    P.scrivi(P.piano_path(@root,'demo'), @yaml)
    assert_equal({bozza:'demo',vista:'yaml'}, a.destinazione)
    assert_equal 'Piano da verificare', a.stato
    assert_equal 'da_realizzare', a.categoria
    P.scrivi(P.piano_path(@root,'demo'), '[')
    assert a.errore
    assert_equal 'Piano YAML da verificare', a.prossimo
    assert_equal 'Piano YAML da correggere', a.stato
    assert_equal 'da_realizzare', a.categoria
  end
  def test_percorso_e_documenti
    p = P.importa(@root,'demo',@yaml); s = p.step('01')
    assert_equal P::FASI, a.fasi.map { |f| f['id'] }
    assert_equal 7, a.fasi_totali
    assert_equal 0, a.percentuale
    assert_equal 'pianificazione', a.destinazione[:fase]
    assert_equal 'aperti', a.categoria
    s.conferma!('pianificazione'); s.conferma!('progettazione')
    assert_equal 'approvazione', a.destinazione[:fase]
    assert_equal 2, a.fasi_completate
    File.unlink(s.path('progettazione'))
    assert_equal 'progettazione', a.destinazione[:fase]
    assert_raises(ArgumentError) { s.conferma!('progettazione') }
    refute a.percorso.find { |f| f['id']=='progettazione' }['file_presente']
  end
  def test_aggiunta_e_cascata
    p = P.importa(@root,'demo',@yaml); s = p.step('01')
    P::FASI.each { |f| s.conferma!(f) }
    assert_equal 100, a.percentuale
    assert_equal 'chiusi', a.categoria
    assert_equal({piano:'demo'}, a.destinazione)
    p.modifica!(titolo:'Demo',descrizione:nil,elenco:[{'id'=>'01','titolo'=>'Uno'},{'id'=>'02','titolo'=>'Due'}])
    assert_equal 14, a.fasi_totali
    assert_equal 1, a.steps_completati
    assert_equal 50, a.percentuale
    assert_equal '02', a.destinazione[:step]
    p.step('02').avvia!('pianificazione')
    assert_equal 'aperti', a.categoria
    assert_equal 'pianificazione', a.destinazione[:fase]
    p.step('02').termina!('pianificazione')
    key = P.elimina!(@root,'demo','step','02')
    assert_equal 100, a.percentuale
    P.recupera!(@root,key)
    assert_equal 50, a.percentuale
    P.elimina!(@root,'demo','piano')
    assert_equal 'prompt', a.destinazione[:vista]
  end
end

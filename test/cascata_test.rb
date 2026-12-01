require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
require_relative '../app/models/rails4b_ai_flow/step'

class CascataTest < Minitest::Test
  P = Rails4bAiFlow::Piano
  def con_metodo_classe(owner, nome, sostituto)
    singleton = owner.singleton_class
    originale = singleton.instance_method(nome)
    singleton.define_method(nome, &sostituto)
    yield
  ensure
    singleton.define_method(nome, originale) if originale
  end
  def setup
    @root = Dir.mktmpdir
    @yaml = YAML.dump({'titolo'=>'Demo','steps'=>%w[01 02 03].map { |id| {'id'=>id,'titolo'=>id,'stima_minuti'=>60} }})
    @piano = crea('demo')
    @altro = crea('altro')
  end
  def teardown
    FileUtils.remove_entry(@root)
  end
  def crea(nome)
    P.scrivi(P.bozza_path(@root,nome), '# Demo')
    P.importa(@root,nome,@yaml)
  end
  def snapshot(path)
    Dir.glob(File.join(path,'**','*'),File::FNM_DOTMATCH).select { |x| File.file?(x) }.to_h { |x| [x.delete_prefix(path+'/'),File.binread(x)] }
  end
  def test_cascata_bozza_e_piano_con_file_aggiuntivi
    base = File.join(@root,'piani','demo')
    P.scrivi(File.join(base,'viste_html','test.html'),'<h1>Test</h1>')
    P.scrivi(File.join(base,'dati','extra.json'),'{}')
    P.scrivi(File.join(@root,'codice.rb'),'# non toccare')
    before = snapshot(base); other = snapshot(File.join(@root,'piani','altro'))
    yaml = File.binread(@piano.path)
    key = P.elimina!(@root,'demo','piano')
    refute File.exist?(base); refute File.exist?(@piano.path)
    assert File.file?(P.bozza_path(@root,'demo'))
    assert_equal other,snapshot(File.join(@root,'piani','altro'))
    P.recupera!(@root,key)
    assert_equal before,snapshot(base); assert_equal yaml,File.binread(@piano.path)
    key = P.elimina!(@root,'demo','bozza')
    refute File.exist?(base); refute File.exist?(@piano.path); refute File.exist?(P.bozza_path(@root,'demo'))
    assert_equal '# non toccare', File.read(File.join(@root,'codice.rb'))
    assert_equal other,snapshot(File.join(@root,'piani','altro'))
    P.recupera!(@root,key)
    assert_equal before,snapshot(base); assert_equal yaml,File.binread(@piano.path)
    assert_equal '# Demo',File.read(P.bozza_path(@root,'demo'))
  end
  def test_elimina_step_non_invalida_precedenti
    @piano.steps.each { |s| s.conferma!('pianificazione'); s.conferma!('progettazione') }
    doc = @piano.step('02').documento('progettazione')
    key = P.elimina!(@root,'demo','step','02')
    p = P.new(@root,'demo')
    assert_equal %w[01 03],p.steps.map(&:id)
    assert p.step('01').ok?('progettazione'); refute p.step('03').ok?('progettazione')
    refute File.exist?(File.join(@root,'piani','demo','02'))
    P.recupera!(@root,key)
    p = P.new(@root,'demo')
    assert_equal %w[01 02 03],p.steps.map(&:id)
    assert p.step('01').ok?('progettazione'); refute p.step('02').ok?('progettazione')
    assert_equal doc,p.step('02').documento('progettazione')
    assert_equal 2,p.step('02').dati['storico_approvazioni'].size
  end
  def test_impatto_vincolato_e_sessioni
    token = P.impatto(@root,'demo','bozza')['token']
    assert_equal token,P.impatto(@root,'demo','bozza','')['token']
    refute_equal token,P.impatto(@root,'demo','piano')['token']
    refute_equal token,P.impatto(@root,'demo','bozza',operazione:'bozza',payload:'nuovo')['token']
    refute_equal P.impatto(@root,'demo','step','01')['token'],P.impatto(@root,'demo','step','02')['token']
    File.write(@piano.step('03').path('progettazione'),'# cambiato')
    refute_equal token,P.impatto(@root,'demo','bozza')['token']
    @piano.step('03').avvia!('pianificazione')
    assert_equal 1,P.impatto(@root,'demo','step','01')['attive']
    %w[bozza piano step].each { |tipo| assert_raises(ArgumentError) { P.elimina!(@root,'demo',tipo,tipo=='step' ? '01' : nil) } }
    assert File.file?(@piano.path)
    assert_empty P.cestino(@root)
  end
  def test_yaml_non_valido_confermato_e_recuperabile
    raw = "titolo: [non valido\n"
    File.write(@piano.path,raw)
    imp = P.impatto(@root,'demo','bozza')
    assert imp['piano_non_valido']; assert_nil imp['attive']; assert_operator imp['documenti'],:>,0
    assert_raises(ArgumentError) { P.elimina!(@root,'demo','bozza') }
    assert File.file?(@piano.path)
    key = P.elimina!(@root,'demo','bozza',consenti_non_valido:true)
    refute File.exist?(@piano.path); refute File.exist?(P.bozza_path(@root,'demo'))
    P.recupera!(@root,key)
    assert_equal raw,File.read(@piano.path)
    assert File.file?(P.bozza_path(@root,'demo'))
  end
  def test_rollback_eliminazione
    base = File.join(@root,'piani','demo'); original = snapshot(@root)
    rename = File.method(:rename)
    failure = ->(src,dst) { raise Errno::EACCES, 'simulato' if src == base; rename.call(src,dst) }
    con_metodo_classe(File, :rename, failure) { assert_raises(Errno::EACCES) { P.elimina!(@root,'demo','bozza') } }
    assert_equal original,snapshot(@root)
    assert_empty P.cestino(@root)
  end
  def test_rollback_recupero_e_conflitto
    key = P.elimina!(@root,'demo','bozza'); original = snapshot(@root)
    piano_destinazione = P.piano_path(@root,'demo')
    rename = File.method(:rename)
    failure = ->(src,dst) { raise Errno::EACCES, 'simulato' if dst == piano_destinazione; rename.call(src,dst) }
    con_metodo_classe(File, :rename, failure) { assert_raises(Errno::EACCES) { P.recupera!(@root,key) } }
    assert_equal original,snapshot(@root)
    P.scrivi(P.bozza_path(@root,'demo'),'# Nuova')
    assert_raises(ArgumentError) { P.recupera!(@root,key) }
    assert_equal '# Nuova',File.read(P.bozza_path(@root,'demo'))
    assert_equal 1,P.cestino(@root).size
  end
  def test_bozza_modificata_invalida_avanzamento
    @piano.step('01').conferma!('pianificazione')
    assert_equal 1,@piano.step('01').completate
    P.salva_bozza!(@root,'demo','# Modificata')
    assert_equal 0,@piano.percentuale
    assert_raises(ArgumentError) { @piano.step('01').conferma!('pianificazione') }
    @piano.riconferma_bozza!
    assert_equal 0,@piano.step('01').completate
    assert_equal 1,@piano.step('01').dati['storico_approvazioni'].size
  end
end

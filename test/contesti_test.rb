require 'minitest/autorun'
require_relative '../lib/rails4b_ai_flow/contesti'

# Model finto con l'interfaccia minima usata da Contesti (column_names, where, order, limit, pluck, exists?).
class ContestiModelFinto
  def self.crea(colonne, righe)
    Class.new do
      define_singleton_method(:column_names) { colonne }
      define_singleton_method(:righe) { righe }
      define_singleton_method(:where) { |cond| ContestiModelFinto::Relazione.new(righe.select { |r| cond.all? { |k, v| r[k.to_s] == v } }) }
      define_singleton_method(:order) { |col| ContestiModelFinto::Relazione.new(righe).order(col) }
      define_singleton_method(:pluck) { |*cols| righe.map { |r| cols.map { |c| r[c] } } }
    end
  end

  class Relazione
    def initialize(righe); @righe = righe; end
    def order(col); Relazione.new(@righe.sort_by { |r| r[col].to_s }); end
    def limit(n); Relazione.new(@righe.first(n)); end
    def pluck(*cols); @righe.map { |r| cols.map { |c| r[c] } }; end
    def exists?; @righe.any?; end
  end
end

class ContestiTest < Minitest::Test
  C = Rails4bAiFlow::Contesti

  def setup
    C.ripristina!
    Object.const_set(:Node, ContestiModelFinto.crea(%w[slug title], [
      {'slug'=>'posturacorretta', 'title'=>'PosturaCorretta'},
      {'slug'=>'flowpulse', 'title'=>'Flowpulse'},
      {'slug'=>'senza-titolo', 'title'=>''}
    ]))
    Object.const_set(:Domain, ContestiModelFinto.crea(%w[hostname active], [
      {'hostname'=>'posturacorretta.org', 'active'=>true},
      {'hostname'=>'svuotamente.it', 'active'=>false}
    ]))
  end

  def teardown
    %i[Node Domain Profile Account].each { |c| Object.send(:remove_const, c) if Object.const_defined?(c) }
    C.ripristina!
  end

  def test_model_presente_propone_gli_slug_ordinati
    assert C.disponibile?('node')
    assert_equal [['flowpulse', 'Flowpulse'], ['posturacorretta', 'PosturaCorretta'], ['senza-titolo', 'senza-titolo']], C.opzioni('node')
  end

  def test_model_assente_resta_testo_libero
    refute C.disponibile?('profilo')
    assert_equal [], C.opzioni('profilo')
    assert_nil C.esiste?('profilo', 'markpostura')
  end

  def test_solo_record_attivi_se_esiste_la_colonna_active
    assert_equal [['posturacorretta.org', 'posturacorretta.org']], C.opzioni('dominio')
  end

  def test_esiste_verifica_lo_slug_scritto
    assert_equal true, C.esiste?('node', 'posturacorretta')
    assert_equal false, C.esiste?('node', 'inventato')
    assert_nil C.esiste?('node', '  ')
  end

  def test_colonna_mancante_rende_il_campo_testo_libero
    Object.const_set(:Profile, ContestiModelFinto.crea(%w[name], [{'name'=>'x'}]))
    refute C.disponibile?('profilo')
  end

  def test_configurazione_e_disattivazione
    Object.const_set(:Account, ContestiModelFinto.crea(%w[handle name], [{'handle'=>'markpostura', 'name'=>'Mark'}]))
    C.configura('profilo', model: 'Account', slug: 'handle', etichetta: 'name')
    assert_equal [['markpostura', 'Mark']], C.opzioni('profilo')
    C.disattiva('node')
    refute C.disponibile?('node')
    assert_raises(ArgumentError) { C.configura('brand', model: 'Node', slug: 'slug') }
  end

  def test_node_raggruppati_per_dominio_risalendo_i_genitori
    Object.send(:remove_const, :Node)
    Object.send(:remove_const, :Domain)
    Object.const_set(:Node, ContestiModelFinto.crea(%w[id parent_id slug title], [
      {'id'=>1, 'parent_id'=>nil, 'slug'=>'flowpulse', 'title'=>'Flowpulse'},
      {'id'=>2, 'parent_id'=>1, 'slug'=>'posturacorretta', 'title'=>'PosturaCorretta'},
      {'id'=>3, 'parent_id'=>2, 'slug'=>'lezione-1', 'title'=>'Lezione 1'},
      {'id'=>4, 'parent_id'=>nil, 'slug'=>'orfano', 'title'=>'Orfano'}
    ]))
    Object.const_set(:Domain, ContestiModelFinto.crea(%w[hostname node_id active], [
      {'hostname'=>'flowpulse.net', 'node_id'=>1, 'active'=>true},
      {'hostname'=>'posturacorretta.org', 'node_id'=>2, 'active'=>true},
      {'hostname'=>'vecchio.it', 'node_id'=>3, 'active'=>false}
    ]))
    assert_equal [
      ['flowpulse', 'flowpulse.net · Flowpulse'],
      ['lezione-1', 'posturacorretta.org · Lezione 1'],
      ['posturacorretta', 'posturacorretta.org · PosturaCorretta'],
      ['orfano', 'Orfano']
    ], C.opzioni_node
  end

  def test_node_senza_colonne_di_gerarchia_usa_i_suggerimenti_semplici
    assert_equal C.opzioni('node'), C.opzioni_node
  end

  def test_errore_del_database_torna_al_testo_libero
    Object.send(:remove_const, :Node)
    Object.const_set(:Node, Class.new { def self.column_names; raise 'database non raggiungibile'; end; def self.where(*); end; def self.order(*); end; def self.pluck(*); end })
    refute C.disponibile?('node')
    assert_equal [], C.opzioni('node')
  end
end

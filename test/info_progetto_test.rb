require 'minitest/autorun'
require 'yaml'
require_relative '../app/models/rails4b_ai_flow/piano'

class InfoProgettoTest < Minitest::Test
  P = Rails4bAiFlow::Piano

  def leggi(extra)
    P.leggi_yaml(YAML.dump({'titolo'=>'Prova', 'steps'=>[]}.merge(extra)))
  end

  def test_campi_del_contesto
    assert_equal %w[dominio node profilo responsabile], P::INFO_PROGETTO
  end

  def test_brand_diventa_node
    dati = leggi('brand'=>' posturacorretta ')
    assert_equal 'posturacorretta', dati['node']
    refute dati.key?('brand')
  end

  def test_node_esistente_non_viene_sovrascritto_da_brand
    dati = leggi('brand'=>'vecchio', 'node'=>'nuovo')
    assert_equal 'nuovo', dati['node']
    refute dati.key?('brand')
  end

  def test_brand_vuoto_viene_tolto_senza_creare_node
    dati = leggi('brand'=>'  ')
    refute dati.key?('brand')
    refute dati.key?('node')
  end

  def test_info_pulite_accetta_node_e_profilo
    info = P.info_pulite('dominio'=>'posturacorretta.org', 'node'=>'test-del-tuo-stato-di-salute', 'profilo'=>'markpostura', 'brand'=>'ignorato')
    assert_equal({'dominio'=>'posturacorretta.org', 'node'=>'test-del-tuo-stato-di-salute', 'profilo'=>'markpostura', 'responsabile'=>''}, info)
  end

  def test_profilo_non_testuale_non_valido
    assert_raises(ArgumentError) { leggi('profilo'=>['markpostura']) }
  end
end

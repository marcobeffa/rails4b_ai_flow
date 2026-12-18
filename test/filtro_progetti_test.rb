require 'minitest/autorun'
require_relative '../lib/rails4b_ai_flow/contesti'
require_relative '../lib/rails4b_ai_flow/filtro_progetti'

class FiltroProgettiTest < Minitest::Test
  # flowpulse (flowpulse.net, profilo fp) → posturacorretta (posturacorretta.org, profilo markpostura)
  #   → corso → lezione ; flowpulse → altro (senza dominio proprio) ; isolato (nessun dominio)
  def catalogo
    Rails4bAiFlow::CatalogoContesti.new(
      nodi: [
        [1, nil, 'flowpulse', 'Flowpulse'],
        [2, 1, 'posturacorretta', 'PosturaCorretta'],
        [3, 2, 'corso', 'Corso'],
        [4, 3, 'lezione', 'Lezione'],
        [5, 1, 'altro', 'Altro'],
        [6, nil, 'isolato', 'Isolato']
      ],
      domini: {1 => 'flowpulse.net', 2 => 'posturacorretta.org'},
      profili: {1 => 'fp', 2 => 'markpostura'}
    )
  end

  def filtro(valori)
    Rails4bAiFlow::FiltroProgetti.new(valori, catalogo)
  end

  def test_dominio_del_node_e_il_dominio_piu_vicino
    c = catalogo
    assert_equal 'posturacorretta.org', c.dominio_di('lezione')
    assert_equal 'flowpulse.net', c.dominio_di('altro')
    assert_nil c.dominio_di('isolato')
    assert_nil c.dominio_di('inventato')
  end

  def test_profilo_del_node_e_quello_del_suo_dominio
    assert_equal 'markpostura', catalogo.profilo_di('lezione')
    assert_equal 'fp', catalogo.profilo_di('altro')
    assert_nil catalogo.profilo_di('isolato')
  end

  def test_discendenti_del_dominio
    assert_equal %w[posturacorretta corso lezione], catalogo.discendenti('posturacorretta.org')
    assert_equal %w[flowpulse posturacorretta altro corso lezione].sort, catalogo.discendenti('flowpulse.net').sort
    assert_equal [], catalogo.discendenti('inesistente.it')
  end

  def test_domini_del_profilo
    assert_equal ['posturacorretta.org'], catalogo.domini_del_profilo('markpostura')
    assert_equal [], catalogo.domini_del_profilo('nessuno')
  end

  def test_senza_filtri_passano_tutti
    f = filtro({})
    refute f.attivo?
    assert f.include?({})
    assert f.include?('node' => 'lezione')
  end

  def test_scegliere_il_node_deduce_dominio_e_profilo
    f = filtro('node' => 'lezione')
    assert_equal 'posturacorretta.org', f.valore('dominio')
    assert_equal 'markpostura', f.valore('profilo')
    assert f.include?('node' => 'lezione')
    refute f.include?('node' => 'corso')
    refute f.include?('dominio' => 'posturacorretta.org')
  end

  def test_valori_scritti_non_vengono_sovrascritti_dalla_deduzione
    f = filtro('node' => 'lezione', 'profilo' => 'altro-profilo')
    assert_equal 'altro-profilo', f.valore('profilo')
  end

  def test_dominio_filtra_per_campo_o_per_node_discendente
    f = filtro('dominio' => 'posturacorretta.org')
    assert f.include?('dominio' => 'posturacorretta.org')
    assert f.include?('node' => 'lezione')
    refute f.include?('node' => 'altro')
    refute f.include?('dominio' => 'flowpulse.net', 'node' => 'flowpulse')
    refute f.include?({})
  end

  def test_profilo_scritto_o_dedotto
    f = filtro('profilo' => 'markpostura')
    assert f.include?('profilo' => 'markpostura')
    assert f.include?('node' => 'corso')
    assert f.include?('dominio' => 'posturacorretta.org')
    refute f.include?('profilo' => 'fp', 'node' => 'corso')
    refute f.include?('node' => 'isolato')
  end

  def test_filtri_combinati
    f = filtro('profilo' => 'markpostura', 'dominio' => 'posturacorretta.org')
    assert f.include?('node' => 'lezione', 'profilo' => 'markpostura')
    refute f.include?('node' => 'lezione', 'profilo' => 'fp')
  end

  def test_parametri_e_dominio_effettivo
    f = filtro('node' => 'lezione', 'profilo' => '', 'dominio' => ' ')
    assert_equal({'node' => 'lezione'}, f.parametri)
    assert_equal 'posturacorretta.org', f.dominio_effettivo
    assert_equal 'flowpulse.net', filtro('dominio' => 'flowpulse.net').dominio_effettivo
  end

  def test_senza_catalogo_confronta_solo_il_testo
    f = Rails4bAiFlow::FiltroProgetti.new('dominio' => 'posturacorretta.org')
    assert f.include?('dominio' => 'posturacorretta.org')
    refute f.include?('node' => 'lezione')
    g = Rails4bAiFlow::FiltroProgetti.new('node' => 'scritto-a-mano')
    assert g.include?('node' => 'scritto-a-mano')
    assert_equal '', g.valore('dominio')
  end

  def test_contesti_senza_model_restituisce_catalogo_vuoto
    Rails4bAiFlow::Contesti.ripristina!
    Rails4bAiFlow::Contesti.disattiva('node')
    assert Rails4bAiFlow::Contesti.catalogo.vuoto?
  ensure
    Rails4bAiFlow::Contesti.ripristina!
  end
end

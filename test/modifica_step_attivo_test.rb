require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
require_relative '../app/models/rails4b_ai_flow/step'

class ModificaStepAttivoTest < Minitest::Test
  P = Rails4bAiFlow::Piano

  def setup
    @root = Dir.mktmpdir
    @nome = P.crea(@root, 'Demo', 'Descrizione')
    @piano = P.new(@root, @nome)
    @primo = @piano.aggiungi_step!(titolo: 'Uno', descrizione: 'Obiettivo uno')
    @secondo = @piano.aggiungi_step!(titolo: 'Due', descrizione: 'Obiettivo due')
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_modifica_step_con_sessione_attiva_conserva_il_cronometro
    @primo.avvia!(ora: Time.new(2026, 12, 18, 19, 49, 5, '+01:00'))
    sessione = @primo.sessione_aperta.dup

    aggiornato = @piano.modifica_step!(@primo.id, titolo: 'Uno aggiornato', descrizione: 'Nuovo obiettivo')

    assert_equal 'Uno aggiornato', aggiornato.dati['titolo']
    assert_equal 'Nuovo obiettivo', aggiornato.dati['descrizione']
    assert_equal sessione, aggiornato.sessione_aperta
    assert_nil aggiornato.sessione_aperta['fine']
  end

  def test_modifica_step_diverso_da_quello_attivo_resta_bloccata
    @primo.avvia!

    errore = assert_raises(ArgumentError) do
      @piano.modifica_step!(@secondo.id, titolo: 'Due aggiornato', descrizione: 'Nuovo obiettivo')
    end

    assert_equal 'Concludi prima la sessione attiva su un altro step', errore.message
    assert_equal 'Due', @piano.step(@secondo.id).dati['titolo']
  end
end

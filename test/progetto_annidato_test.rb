require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
require_relative '../app/models/rails4b_ai_flow/progetto_annidato'
require_relative '../app/models/rails4b_ai_flow/step'

class ProgettoAnnidatoTest < Minitest::Test
  def test_copia_dima_esegue_sottostep_e_non_modifica_origine
    Dir.mktmpdir do |root|
      Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.piano_path(root, 'dima'), YAML.dump(
        'titolo'=>'Dima migrazione', 'descrizione'=>'Passi comuni',
        'steps'=>[{'id'=>'01_inventario','titolo'=>'Inventario','descrizione'=>'Elenca'}, {'id'=>'02_verifica','titolo'=>'Verifica','descrizione'=>'Controlla'}]
      ))
      Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.piano_path(root, 'principale'), YAML.dump(
        'titolo'=>'Principale', 'steps'=>[{'id'=>'15_corsi','titolo'=>'Corsi','descrizione'=>'Migra','sessioni'=>[]}]
      ))
      piano = Rails4bAiFlow::Piano.new(root, 'principale')
      annidato = piano.copia_progetto_annidato!('15_corsi', 'dima', ora: Time.iso8601('2026-12-06T10:00:00+01:00'))
      assert_equal %w[01_inventario 02_verifica], annidato.steps.map(&:id)
      assert_equal 'dima', annidato.dati.dig('origine', 'piano')
      assert_raises(ArgumentError) { piano.step('15_corsi').concludi_rapido! }
      annidato.steps.each { |s| s.concludi_rapido!(ora: Time.iso8601('2026-12-06T11:00:00+01:00')) }
      piano.step('15_corsi').concludi_rapido!(ora: Time.iso8601('2026-12-06T12:00:00+01:00'))
      assert piano.step('15_corsi').concluso?
      refute Rails4bAiFlow::Piano.new(root, 'dima').steps.first.concluso?
    end
  end

  def test_elimina_solo_copia_non_iniziata
    Dir.mktmpdir do |root|
      prepara_piani(root)
      piano = Rails4bAiFlow::Piano.new(root, 'principale')
      piano.copia_progetto_annidato!('15_corsi', 'dima')
      assert piano.rimuovi_progetto_annidato!('15_corsi')
      refute Rails4bAiFlow::Piano.new(root, 'principale').step('15_corsi').progetto_annidato
      assert File.file?(Rails4bAiFlow::Piano.piano_path(root, 'dima'))

      piano = Rails4bAiFlow::Piano.new(root, 'principale')
      annidato = piano.copia_progetto_annidato!('15_corsi', 'dima')
      annidato.steps.first.avvia!(ora: Time.iso8601('2026-12-07T10:00:00+01:00'))
      annidato.steps.first.termina!(ora: Time.iso8601('2026-12-07T10:05:00+01:00'))
      assert_raises(ArgumentError) { piano.rimuovi_progetto_annidato!('15_corsi') }
      assert Rails4bAiFlow::Piano.new(root, 'principale').step('15_corsi').progetto_annidato
    end
  end

  private

  def prepara_piani(root)
    Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.piano_path(root, 'dima'), YAML.dump(
      'titolo'=>'Dima', 'steps'=>[{'id'=>'01','titolo'=>'Uno','sessioni'=>[]}]
    ))
    Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.piano_path(root, 'principale'), YAML.dump(
      'titolo'=>'Principale', 'steps'=>[{'id'=>'15_corsi','titolo'=>'Corsi','sessioni'=>[]}]
    ))
  end
end

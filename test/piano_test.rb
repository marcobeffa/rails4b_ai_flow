require 'minitest/autorun'
require 'tmpdir'
require_relative '../app/models/rails4b_ai_flow/piano'
require_relative '../app/models/rails4b_ai_flow/step'
class PianoTest < Minitest::Test
  def test_ciclo
    Dir.mktmpdir do |dir|
      Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.bozza_path(dir,'demo'), '# Demo')
      p = Rails4bAiFlow::Piano.importa(dir, 'demo', "titolo: Demo\nsteps:\n  - id: '01'\n    titolo: Base\n")
      s = p.step('01')
      assert File.file?(s.path('progettazione'))
      assert_equal 0, p.percentuale
      assert_raises(ArgumentError) { s.conferma!('implementazione') }
      s.conferma!('pianificazione'); s.conferma!('progettazione'); s.conferma!('approvazione')
      assert_equal 3, s.completate
      File.write(s.path('progettazione'), '# Nuova soluzione')
      assert_equal 1, s.completate
      p.genera!
      assert_equal '# Nuova soluzione', s.documento('progettazione')
      assert_raises(ArgumentError) { Rails4bAiFlow::Piano.importa(dir, '../x', 'a') }
      assert_equal 1, Rails4bAiFlow::Piano.elenco(dir).length
    end
  end
  def test_prompt_e_stati
    Dir.mktmpdir do |dir|
      Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.bozza_path(dir,'demo'), '# Demo')
      p = Rails4bAiFlow::Piano.importa(dir, 'demo', "titolo: Demo\nsteps:\n  - id: '01'\n    titolo: Base\n")
      s = p.step('01')
      assert_includes s.prompt('progettazione'), 'docs_rails4b/piani/demo/01/progettazione.md'
      assert_includes s.prompt('progettazione'), 'Non modificare il codice applicativo'
      s.aggiorna_stato!('progettazione', 'in_lavorazione')
      assert_equal 'in_lavorazione', s.stato('progettazione')
      refute s.ok?('progettazione')
      assert_raises(ArgumentError) { s.aggiorna_stato!('progettazione', 'OK') }
      s.conferma!('pianificazione')
      s.salva_documento!('progettazione', '# Soluzione')
      assert_equal 'da_supervisionare', s.stato('progettazione')
      s.conferma!('progettazione')
      assert_equal 'OK', s.stato('progettazione')
      File.write(s.path('progettazione'), '# Modificato')
      assert_equal 'da_rivedere', s.stato('progettazione')
      assert_equal 'da_rivedere', Rails4bAiFlow::Piano.new(dir, 'demo').step('01').stato('progettazione')
    end
  end

end
class DemoTest < Minitest::Test
  def test_demo_and_idempotence
    Dir.mktmpdir do |dir|
      assert_equal 2, Rails4bAiFlow::Piano.demo!(dir).size
      piani = Rails4bAiFlow::Piano.elenco(dir)
      assert_equal 2, piani.size
      assert_equal 6, piani.sum { |p| p.steps.size }
      piani.each do |p|
        p.steps.each do |s|
          Rails4bAiFlow::Step::DOCUMENTI.each_key { |fase| assert File.file?(s.path(fase)) }
          refute s.ok?('implementazione')
          refute s.ok?('deploy')
        end
      end
      step = piani.first.steps.first
      File.write(step.path('progettazione'), '# Mio documento')
      assert_empty Rails4bAiFlow::Piano.demo!(dir)
      assert_equal '# Mio documento', step.documento('progettazione')
    end
  end
end

class SessioniTest < Minitest::Test
  def test_sessioni_persistenti_e_approvazione
    Dir.mktmpdir do |dir|
      yaml = "titolo: Demo\nsteps:\n  - id: '01'\n    titolo: Base\n  - id: '02'\n    titolo: Altro\n"
      Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.bozza_path(dir,'demo'), '# Demo')
      p = Rails4bAiFlow::Piano.importa(dir, 'demo', yaml)
      Rails4bAiFlow::Piano.scrivi(Rails4bAiFlow::Piano.bozza_path(dir,'altro'), '# Altro')
      Rails4bAiFlow::Piano.importa(dir, 'altro', yaml)
      t = Time.iso8601('2026-01-01T09:00:00+01:00')
      s = p.step('01')
      assert_raises(ArgumentError) { s.avvia!('progettazione', ora: t) }
      s.avvia!('pianificazione', modello: 'GPT', ora: t)
      assert_raises(ArgumentError) { p.step('02').avvia!('pianificazione', ora: t) }
      assert_raises(ArgumentError) { Rails4bAiFlow::Piano.new(dir, 'altro').step('01').avvia!('pianificazione', ora: t) }
      p = Rails4bAiFlow::Piano.new(dir, 'demo'); s = p.step('01')
      assert_equal 60, s.secondi('pianificazione', ora: t+60)
      s.termina!('pianificazione', ora: t+600, note: 'Prima parte')
      refute s.ok?('pianificazione')
      assert_equal 10, s.minuti_totali
      s.avvia!('pianificazione', ora: t+1200)
      s.conferma!('pianificazione', ora: t+1500, note: 'Finito')
      s = Rails4bAiFlow::Piano.new(dir, 'demo').step('01')
      assert s.ok?('pianificazione')
      assert_nil s.sessione_aperta
      assert_equal 15, s.minuti_totali
      assert_equal 'Prima parte', s.sessioni.first['note']
      assert_equal 'completata', s.sessioni.last['esito']
      assert_equal 15, s.dati['tempo_impiegato']
      s.correggi_sessione!('pianificazione', 0, inizio: t.iso8601, fine: (t+300).iso8601, note: 'Corretto')
      assert_equal 10, s.minuti_totali
      assert s.ok?('pianificazione')
    end
  end
  def test_vecchio_piano
    Dir.mktmpdir do |dir|
      File.write(File.join(dir,'vecchio.yml'), "titolo: Vecchio\nsteps:\n  - id: '01'\n    titolo: Base\n    tempo_impiegato: 25\n")
      Rails4bAiFlow::Piano.migra!(dir)
      p = Rails4bAiFlow::Piano.new(dir,'vecchio')
      assert_equal 25, p.step('01').minuti_totali
      p.salva!
      assert_equal 25, Rails4bAiFlow::Piano.new(dir,'vecchio').step('01').minuti_totali
    end
  end
end

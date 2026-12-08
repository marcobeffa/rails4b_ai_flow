module Rails4bAiFlow
  # Istanza indipendente copiata da una dima esterna e conservata nello YAML dello step principale.
  class ProgettoAnnidato
    attr_reader :piano_principale, :step_principale, :dati

    def initialize(piano_principale, step_principale, dati)
      @piano_principale, @step_principale, @dati = piano_principale, step_principale, dati
    end

    def nome = piano_principale.nome
    def root = piano_principale.root
    def prompt_step_modello = piano_principale.prompt_step_modello
    def salva! = piano_principale.salva!
    def steps = dati.fetch('steps').map { |s| Step.new(self, s) }
    def step(id) = steps.find { |s| s.id == id } || raise(ArgumentError, 'Sottostep inesistente')
    def completato? = steps.all?(&:completato?)
    def steps_completati = steps.count(&:completato?)
    def iniziato? = steps.any? { |s| s.sessioni.any? || s.concluso? || s.dati['tempo_precedente_minuti'].to_i.positive? }
    def eliminabile? = !step_principale.concluso? && !iniziato?
    def riferimento_step(step) = "#{step_principale.id}/#{step.id}"
  end
end

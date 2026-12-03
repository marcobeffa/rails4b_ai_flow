Rails4bAiFlow::Engine.routes.draw do
  root 'piani#index'
  get 'impatto', to: 'piani#impatto', as: :impatto
  post 'impatto', to: 'piani#impatto'
  %w[crea descrizione step_yaml conclusione_step sessione chiusura struttura recupera].each do |azione|
    post azione, to: "piani##{azione}", as: azione
  end
end

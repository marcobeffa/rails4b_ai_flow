Rails4bAiFlow::Engine.routes.draw do
  root 'piani#index'
  %w[migra struttura recupera].each { |azione| post azione, to: "piani##{azione}", as: azione }
  get 'impatto', to: 'piani#impatto', as: :impatto
  post 'impatto', to: 'piani#impatto'
  post 'bozza', to: 'piani#bozza', as: :bozza
  post 'importa', to: 'piani#importa', as: :importa
  post 'salva', to: 'piani#salva', as: :salva
  post 'conferma', to: 'piani#conferma', as: :conferma
  post 'stato', to: 'piani#stato', as: :stato
  post 'sessione', to: 'piani#sessione', as: :sessione
  post 'genera', to: 'piani#genera', as: :genera
  post 'step_yaml', to: 'piani#step_yaml', as: :step_yaml
end

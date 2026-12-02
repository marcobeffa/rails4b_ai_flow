Rails4bAiFlow::Engine.routes.draw do
  root 'piani#index'
  %w[migra struttura recupera].each { |azione| post azione, to: "piani##{azione}", as: azione }
  get 'impatto', to: 'piani#impatto', as: :impatto
  post 'impatto', to: 'piani#impatto'
  post 'bozza', to: 'piani#bozza', as: :bozza
  post 'importa', to: 'piani#importa', as: :importa
  post 'stato', to: 'piani#stato', as: :stato
  post 'analisi', to: 'piani#analisi', as: :analisi
  post 'modalita', to: 'piani#modalita', as: :modalita
  post 'progetto', to: 'piani#progetto', as: :progetto
  post 'rilascio', to: 'piani#rilascio', as: :rilascio
  post 'conclusione_step', to: 'piani#conclusione_step', as: :conclusione_step
  post 'chiusura', to: 'piani#chiusura', as: :chiusura
  post 'aggiornamento', to: 'piani#aggiornamento', as: :aggiornamento
  post 'riconferma', to: 'piani#riconferma', as: :riconferma
  post 'sessione', to: 'piani#sessione', as: :sessione
  post 'step_yaml', to: 'piani#step_yaml', as: :step_yaml
end

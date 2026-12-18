module Rails4bAiFlow
  module ContestiHelper
    # Valore di contesto del progetto (dominio, node, profilo) con ⚠ se lo slug scritto
    # non esiste nel database. Nessun avviso se il model non c'è: è testo libero.
    def valore_contesto(campo, valore, prefisso = nil)
      valore = valore.to_s.strip
      return nil if valore.empty?
      testo = prefisso ? "#{prefisso}: #{valore}" : valore
      return testo unless Contesti.esiste?(campo, valore) == false
      safe_join([testo, ' ', content_tag(:span, '⚠', class: 'contesto-mancante', title: "#{campo.capitalize} non trovato nel database")])
    end
  end
end

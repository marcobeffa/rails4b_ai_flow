require 'rails/generators'
module Rails4bAiFlow
  class InstallGenerator < Rails::Generators::Base
    class_option :demo, type: :boolean, default: true, desc: "Crea due progetti dimostrativi (disattiva con --no-demo)"

    def installa
      empty_directory 'docs_rails4b'
      empty_directory 'docs_rails4b/piani'
      empty_directory 'docs_rails4b/cestino'
      require_relative '../../../../app/models/rails4b_ai_flow/piano'
      require_relative '../../../../app/models/rails4b_ai_flow/step'
      # Formato precedente (bozze/*.md + piani/*.yml): le bozze entrano nello YAML del progetto.
      Piano.con_blocco(File.join(destination_root, 'docs_rails4b')) { Piano.unisci_bozze!(File.join(destination_root, 'docs_rails4b')) }
      create_file 'docs_rails4b/.gitkeep', '' unless File.exist?(File.join(destination_root, 'docs_rails4b/.gitkeep'))
      templates = File.expand_path('../../../rails4b_ai_flow/templates', __dir__)
      %w[protocollo.md prompts.yml].each do |name|
        create_file "docs_rails4b/#{name}", File.read(File.join(templates, name)) unless File.exist?(File.join(destination_root, 'docs_rails4b', name))
      end
      %w[AGENTS.md CLAUDE.md].each do |name|
        reference = "\n## Rails4Business\nLeggi docs_rails4b/protocollo.md prima di svolgere un compito Rails4Business.\n"
        path = File.join(destination_root, name)
        if File.exist?(path)
          append_to_file name, reference unless File.read(path).include?('docs_rails4b/protocollo.md')
        else
          create_file name, reference
        end
      end
      if options[:demo]
        require_relative '../../../../app/models/rails4b_ai_flow/piano'
        require_relative '../../../../app/models/rails4b_ai_flow/step'
        Piano.demo!(File.join(destination_root, 'docs_rails4b')).each { |nome| say_status :create, "docs_rails4b/#{nome}.yml", :green }
      end
      route 'mount Rails4bAiFlow::Engine => "/rails4b_ai_flow" if Rails.env.development?' unless File.read(File.join(destination_root, 'config/routes.rb')).include?('mount Rails4bAiFlow::Engine')
    end
  end
end

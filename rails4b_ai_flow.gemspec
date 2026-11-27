Gem::Specification.new do |s|
  s.name = 'rails4b_ai_flow'
  s.version = '0.7.1'
  s.summary = 'Workspace locale di sviluppo supervisionato'
  s.authors = ['Rails4Business']
  s.files = Dir['{app,config,lib,test}/**/*', 'README.md', 'CHANGELOG.md']
  s.require_paths = ['lib']
  s.required_ruby_version = '>= 3.2'
  s.add_dependency 'railties', '>= 8.0', '< 9'
  s.add_dependency 'actionpack', '>= 8.0', '< 9'
end

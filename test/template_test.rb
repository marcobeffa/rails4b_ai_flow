require 'minitest/autorun'
require 'erb'
class TemplateTest < Minitest::Test
  def test_ruby_syntax_of_template
    Dir.glob(File.expand_path('../app/views/**/*.erb', __dir__)).each do |path|
    template = File.read(path, encoding: 'UTF-8')
    # Rails capture helpers accept output blocks; standard ERB doesn't.
    # Convert only those block openers to code tags for the syntax check.
    template = template.gsub(/<%=\s*(form_with\b[^%]*?\bdo\s*\|\w+\|)\s*%>/, '<% \1 %>')
    RubyVM::InstructionSequence.compile(ERB.new(template).src)
    assert true
    end
  end
end

# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"

# Behind SIGFACTORY_STATIC_HYPOTHESIS=1, a plain project's defs are taken
# to be what answers at run time where only a definition the text leaves
# open (a computed name, a receiver it does not name) may replace them.
# Each type the run gives stands on that hypothesis and says so. A
# definition the text settles still withholds.
class StaticHypothesisTest < Minitest::Test
  OPEN = <<~SOURCE
    class Reader
      def size = 3
      def pass(target, name, value) = target.send(name, value)
    end
  SOURCE
  SETTLED = <<~SOURCE
    class Reader
      def size = 3
      define_method(:size) { "three" }
    end
  SOURCE

  def run_rbs(source, switch)
    Dir.mktmpdir do |root|
      Probe.write(root, "reader.gemspec", 'Gem::Specification.new { |s| s.name = "reader" }')
      Probe.write(root, "lib/reader.rb", source)
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      before = ENV.fetch("SIGFACTORY_STATIC_HYPOTHESIS", nil)
      ENV["SIGFACTORY_STATIC_HYPOTHESIS"] = switch
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      kept = JSON.parse(File.read(File.join(root, ".sigfactory/results.json")))
      [Dir[File.join(root, "sig/sigfactory/**/*.rbs")].sum("") { File.read(_1) }, kept.fetch("hypotheses", [])]
    ensure
      ENV["SIGFACTORY_STATIC_HYPOTHESIS"] = before
    end
  end

  def test_an_open_definition_withholds_only_without_the_hypothesis
    written, hypotheses = run_rbs(OPEN, "0")
    assert_match(/def size: \(\) .*-> untyped$/, written)
    assert_empty hypotheses
    written, hypotheses = run_rbs(OPEN, "1")
    assert_match(/%a\{hypothesis: H_static\} def size: \(\) .*-> ::Integer$/, written)
    assert_equal ["H_static"], hypotheses
  end

  def test_a_settled_definition_still_withholds
    written, hypotheses = run_rbs(SETTLED, "1")
    assert_match(/def size: \(\) .*-> untyped$/, written)
    assert_empty hypotheses
  end
end

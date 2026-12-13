# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "portable_library_surface"

class PortableLibrarySurfaceTest < Minitest::Test
  SIGNATURE = <<~RBS
    module ::ActiveSupport
    end
    class ::ActiveSupport::TestCase
      def self.test: (::String) { () [self: instance] -> void } -> void
    end
    module ::ActionDispatch
    end
    class ::ActionDispatch::IntegrationTest < ::ActiveSupport::TestCase
      def get: (::String) -> ::Integer
    end
    interface ::Entry::_Query
      def where: () -> ::Entry::_Query
    end
  RBS

  def render(observation)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "library_surface_observations.json"), JSON.generate(observation))
      PortableLibrarySurface.render(SIGNATURE, dir)
    end
  end

  def observation
    { versions: {}, interfaces: { query: %w[where first], rows: %w[build] },
      classes: { "ActionDispatch::IntegrationTest" => { instance: %w[get assert_response], private_instance: %w[get open_session],
        singleton: %w[test fixtures] }, "ActionMailer::Base" => { instance: %w[mail], private_instance: [], singleton: [] } } }
  end

  def test_adds_only_what_the_class_and_its_ancestors_leave_out
    text, report = render(observation)
    added = text[/^end\nclass ::ActionDispatch::IntegrationTest\n.*\z/m]
    assert_includes added, "def assert_response: "
    assert_includes added, "private def open_session: "
    assert_includes added, "def self.fixtures: "
    refute_match(/def (?:self\.test|get): /, added)
    refute_includes text, "ActionMailer"
    assert_equal({ "ActionDispatch::IntegrationTest" => 3, "query" => 1 }, report[:added])
  end

  def test_fills_an_interface_in_its_one_declaration
    text, = render(observation)
    assert_equal 1, text.scan("interface ::Entry::_Query").size
    assert_match(/interface ::Entry::_Query\n  def first: .*\n  def where: /, text)
    RBS::Parser.parse_signature(text)
  end

  def test_an_unresolved_replay_adds_nothing
    text, report = render({ unresolved: "Rails surface replay version mismatch" })
    assert_equal SIGNATURE, text
    assert_equal "Rails surface replay version mismatch", report[:unresolved]
  end
end

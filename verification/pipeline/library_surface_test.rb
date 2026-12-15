# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "library_surface"

class LibrarySurfaceTest < Minitest::Test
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
      Pipeline::LibrarySurface.render(SIGNATURE, dir)
    end
  end

  def declare(observation)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "library_surface_observations.json"), JSON.generate(observation))
      Pipeline::LibrarySurface.declare(SIGNATURE, dir)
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

  def test_declares_referenced_names_no_contract_declares
    referenced = {
      "ActionMailer::TestCase" => { kind: "class", superclass: "ActiveSupport::TestCase", instance: %w[assert_emails],
        private_instance: [], singleton: [] },
      "ActionController::ParameterMissing" => { kind: "class", superclass: "KeyError", instance: %w[param],
        private_instance: [], singleton: [] },
      "ActionController::RoutingError" => { kind: "class", superclass: "ActionController::ActionControllerError",
        core_superclass: "StandardError", instance: [], private_instance: [], singleton: [], initializes: true },
      "ActionView::Helpers::DateHelper" => { kind: "module", superclass: nil, instance: %w[time_ago_in_words],
        private_instance: [], singleton: [] },
      "ActiveSupport::TestCase" => { kind: "class", superclass: "Minitest::Test", instance: %w[assert_not],
        private_instance: [], singleton: [] }
    }
    text, report = declare(observation.merge(referenced:))
    assert_includes text, "module ::ActionMailer\nend\nclass ::ActionMailer::TestCase < ::ActiveSupport::TestCase\n  def assert_emails: "
    # KeyError takes type arguments the conformance does not know.
    assert_includes text, "class ::ActionController::ParameterMissing\n  def param: "
    # Its own initialize takes what new passes it.
    assert_includes text, "class ::ActionController::RoutingError < ::StandardError\n#{Pipeline::LibrarySurface::INITIALIZE}end\n"
    # Helpers is not a framework root and nothing declares or lists it, so it may be a class.
    refute_includes text, "DateHelper"
    text, = declare(observation.merge(referenced: referenced.merge("ActionView::Helpers" => { kind: "module", instance: [],
      private_instance: [], singleton: [] })))
    assert_includes text, "module ::ActionView\nend\nmodule ::ActionView::Helpers\nend\n"
    assert_includes text, "module ::ActionView::Helpers::DateHelper\n  def time_ago_in_words: "
    assert_includes text, "class ::ActiveSupport::TestCase\n  def assert_not: "
    assert_equal 1, report[:added]["ActionMailer::TestCase"]
  end

  def test_fills_an_interface_in_its_one_declaration
    text, = render(observation)
    assert_equal 1, text.scan("interface ::Entry::_Query").size
    assert_match(/interface ::Entry::_Query\n  def first: .*\n  def where: /, text)
    RBS::Parser.parse_signature(text)
  end

  def test_an_unresolved_conformance_adds_nothing
    text, report = render({ unresolved: "Rails surface conformance version mismatch" })
    assert_equal SIGNATURE, text
    assert_equal "Rails surface conformance version mismatch", report[:unresolved]
  end
  def test_fills_a_class_a_contract_writes_inside_a_module
    signature = <<~RBS
      module ::ActionDispatch
        class Request
          def cookies: () -> ::Hash[::String, ::String?]
          include Mixed
        end
        module Mixed
          def path: () -> ::String
        end
      end
    RBS
    text, report = Dir.mktmpdir do |dir|
      File.write(File.join(dir, "library_surface_observations.json"), JSON.generate(versions: {}, interfaces: { query: [], rows: [] },
        classes: { "ActionDispatch::Request" => { instance: %w[cookies path headers []=], private_instance: [], singleton: [] } }))
      Pipeline::LibrarySurface.render(signature, dir)
    end
    assert_includes text, "class ::ActionDispatch::Request\n  def headers: "
    assert_includes text, "  def []=: "
    assert_equal({ "ActionDispatch::Request" => 2 }, report[:added])
  end
  def test_a_booted_model_answers_what_its_copy_lists
    signature = <<~RBS
      class ::ApplicationRecord
      end
      class ::Shelf < ::ApplicationRecord
        def label: () -> ::String
      end
      interface ::Shelf::_Rows
        def label: () -> ::String
      end
    RBS
    files = { "app/models/shelf.rb" => "class Shelf < ApplicationRecord\nend\n" }
    booted = { "Shelf" => { "instance" => %w[label tidy], "private_instance" => %w[hidden], "singleton" => %w[sorted] } }
    text, report = Pipeline::LibrarySurface.models(signature, files, [{ owner: "Shelf", columns: [] }], booted)
    assert_includes text, "class ::Shelf\n  def tidy: "
    assert_includes text, "  private def hidden: "
    assert_includes text, "  def self.sorted: "
    assert_includes text, "interface ::Shelf::_Rows\n  def sorted: "
    refute_includes text, "def label: (*untyped"
    assert_equal({ "Shelf" => 3, "Shelf::_Rows" => 1 }, report[:added])
  end
  ASSOCIATION = <<~RBS
    interface ::Entry::_Rows
      def where: () -> ::Entry::_Query
      def create!: () -> ::Entry
    end
    interface ::Entry::_Query
      def where: () -> ::Entry::_Query
    end
    interface ::Shelf::_Entries
      def where: () -> ::Shelf::_EntriesQuery
      def create!: () -> ::Entry
    end
    interface ::Shelf::_EntriesQuery
      def where: () -> ::Shelf::_EntriesQuery
    end
    interface ::Shelf::_Notes
      def where: () -> ::Shelf::_NotesQuery
    end
    interface ::Shelf::_NotesQuery
      def where: () -> ::Shelf::_NotesQuery
    end
  RBS

  def association_rows
    { has_many: [{ interface: "::Shelf::_Entries", target: "Entry", refined: true }],
      through: [{ interface: "::Shelf::_Notes", target: "Entry", refined: true }, { interface: "::Shelf::_Plain", target: "Entry" }] }
  end

  def test_an_association_interface_answers_what_the_one_it_copies_answers
    associations = Pipeline::LibrarySurface.associations(association_rows, { "has_many" => true, "through" => true })
    assert_equal({ "::Shelf::_Entries" => "::Entry::_Rows", "::Shelf::_EntriesQuery" => "::Entry::_Query",
      "::Shelf::_Notes" => "::Entry::_Rows", "::Shelf::_NotesQuery" => "::Entry::_Query" }, associations)
    text, = Dir.mktmpdir do |dir|
      File.write(File.join(dir, "library_surface_observations.json"),
        JSON.generate(versions: {}, classes: {}, interfaces: { query: %w[where first destroy_all], rows: %w[where build create!] }))
      Pipeline::LibrarySurface.render(ASSOCIATION, dir, associations)
    end
    RBS::Parser.parse_signature(text)
    assert_match(/interface ::Shelf::_Entries\n  def build: .*\n  def where: /, text)
    assert_match(/interface ::Shelf::_EntriesQuery\n  def destroy_all: .*\n  def first: .*\n  def where: /, text)
    # The through copy leaves create! out on purpose; the target types it,
    # so the surface does not put it back untyped.
    refute_match(/interface ::Shelf::_Notes\n[^i]*def create!/, text)
    assert_match(/interface ::Shelf::_Notes\n  def build: /, text)
  end

  def test_an_association_the_conformance_did_not_see_takes_nothing
    assert_equal({ "::Shelf::_Entries" => "::Entry::_Rows", "::Shelf::_EntriesQuery" => "::Entry::_Query" },
      Pipeline::LibrarySurface.associations(association_rows, { "has_many" => true, "through" => false }))
    assert_empty Pipeline::LibrarySurface.associations(association_rows, nil)
  end

  def test_an_association_interface_hands_a_class_method_on
    signature = "class ::ApplicationRecord\nend\nclass ::Entry < ::ApplicationRecord\nend\n" + ASSOCIATION
    files = { "app/models/entry.rb" => "class Entry < ApplicationRecord\nend\n" }
    booted = { "Entry" => { "instance" => [], "private_instance" => [], "singleton" => %w[recent create!] } }
    associations = Pipeline::LibrarySurface.associations(association_rows, { "has_many" => true, "through" => true })
    text, report = Pipeline::LibrarySurface.models(signature, files, [{ owner: "Entry", columns: [] }], booted, associations)
    RBS::Parser.parse_signature(text)
    assert_match(/interface ::Shelf::_Notes\n  def recent: /, text)
    assert_match(/interface ::Shelf::_NotesQuery\n(?:  def .*\n)*  def recent: /, text)
    refute_match(/interface ::Shelf::_Notes\n[^i]*def create!/, text)
    assert_equal 1, report[:added].fetch("Shelf::_Notes")
  end
end

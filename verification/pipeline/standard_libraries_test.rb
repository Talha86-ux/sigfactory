# frozen_string_literal: true

require "minitest/autorun"
require "pathname"
require "tmpdir"
require_relative "standard_libraries"
require_relative "class_surface"

# An invented library: a tray of stationery.
module Stationery
  class Tray
    def push(item) = (@items ||= []) << item
    def top = @items&.last
    def shuffle = self
    def self.stacked = new

    private

    def sort_items = nil
  end

  module Labels
    def self.plain(text) = text
    def self.bold(text) = text.upcase
  end
end

class StandardLibrariesTest < Minitest::Test
  UNTYPED = PortableApplication::UNTYPED

  # The library's signature, closed: it leaves out methods the classes answer.
  LIBRARY = <<~RBS
    module Stationery
      class Tray[Item]
        def push: (Item) -> self
        def top: () -> Item?
      end
      module Labels
        def self.plain: (String) -> String
      end
    end
  RBS

  # A contract's signature that already declares one of those methods.
  SIGNATURE = <<~RBS
    class ::Stationery::Tray[Item]
      def shuffle: () -> self
    end
  RBS

  # What the conformance prints of a loaded class, through JSON as in a run.
  # Psych, which the test runner loads, gives every class a yaml_tag; it is
  # left out so the expected text does not depend on the runner.
  def listed(value, outside = {})
    row = JSON.parse(JSON.generate(Pipeline::ClassSurface.of(value)))
    row["singleton"] -= ["yaml_tag"]
    row.merge("outside" => { "instance" => [], "singleton" => [] }.merge(outside))
  end

  def observed(outside = {})
    { "Stationery::Tray" => listed(Stationery::Tray, outside), "Stationery::Labels" => listed(Stationery::Labels) }
  end

  def surfaced(signature, observed)
    Dir.mktmpdir do |dir|
      File.write("#{dir}/stationery.rbs", LIBRARY)
      loader = RBS::EnvironmentLoader.new
      loader.add(path: Pathname(dir))
      Pipeline::StandardLibraries.surface(loader, signature, observed, dir)
    end
  end

  def test_each_method_the_class_answers_and_no_signature_declares_is_added_untyped
    added, report = surfaced(SIGNATURE, observed)
    assert_equal <<~RBS, added
      module ::Stationery::Labels
        def self.bold: #{UNTYPED}
      end
      class ::Stationery::Tray[Item]
        private def sort_items: #{UNTYPED}
        def self.stacked: #{UNTYPED}
      end
    RBS
    assert_equal({ "Stationery::Labels" => 1, "Stationery::Tray" => 2 }, report.fetch(:added))
    assert_empty report.fetch(:displaced)
  end

  def test_a_method_only_the_library_declares_is_added_when_no_contract_does
    added, = surfaced("", observed)
    assert_includes added, "  def shuffle: #{UNTYPED}\n"
  end

  def test_the_signatures_with_what_was_added_still_build
    added, = surfaced(SIGNATURE, observed)
    Dir.mktmpdir do |dir|
      File.write("#{dir}/all.rbs", LIBRARY + SIGNATURE + added)
      loader = RBS::EnvironmentLoader.new
      loader.add(path: Pathname(dir))
      builder = RBS::DefinitionBuilder.new(env: RBS::Environment.from_loader(loader).resolve_type_names)
      tray = builder.build_instance(RBS::TypeName.parse("::Stationery::Tray"))
      assert_equal ["() -> self"], tray.methods.fetch(:shuffle).method_types.map(&:to_s)
      assert_equal ["() -> Item?"], tray.methods.fetch(:top).method_types.map(&:to_s)
      assert_includes builder.build_singleton(RBS::TypeName.parse("::Stationery::Labels")).methods.keys, :bold
    end
  end

  def test_a_declared_method_a_gem_defines_again_is_named_and_keeps_its_type
    added, report = surfaced(SIGNATURE, observed("instance" => %w[top shuffle]))
    # shuffle is the contract's, so only the library's own top counts.
    assert_equal({ "Stationery::Tray" => ["#top"] }, report.fetch(:displaced))
    refute_includes added, "def top"
  end

  def test_a_class_the_signature_declares_as_another_kind_is_left_alone
    wrong = observed
    wrong["Stationery::Labels"]["kind"] = "class"
    added, = surfaced(SIGNATURE, wrong)
    refute_includes added, "Labels"
  end

  def test_the_plan_names_the_libraries_own_classes_and_no_core_class
    names = Pipeline::StandardLibraries.plan.fetch(:names)
    assert_equal({ kind: "module", library: "erb" }, names.fetch("ERB::Util"))
    refute names.key?("Array")
    refute names.key?("Time")
  end

  def test_a_name_ruby_would_load_on_first_use_is_not_loaded_by_asking
    Stationery.autoload(:Unopened, "stationery/unopened")
    assert_nil Pipeline::ClassSurface.loaded("Stationery::Unopened")
    assert_nil Pipeline::ClassSurface.loaded("Stationery::Nothing")
    assert_same Stationery::Tray, Pipeline::ClassSurface.loaded("Stationery::Tray")
  end

  def test_the_methods_a_folder_defines
    here = File.join(__dir__, "")
    assert_equal({ instance: %w[push shuffle top], singleton: %w[stacked] }, Pipeline::ClassSurface.defined_under(Stationery::Tray, [here]).transform_values { _1 - ["yaml_tag"] })
    assert_equal({ instance: [], singleton: [] }, Pipeline::ClassSurface.defined_under(Stationery::Tray, ["/nowhere/"]))
  end
end

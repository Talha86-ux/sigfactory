# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "dependency_composition"

class DependencyCompositionTest < Minitest::Test
  APPLICATION = <<~RBS
    class ::Owner
      def same: () -> ::String
    end
  RBS

  def test_retains_one_identical_method_and_adds_nonoverlapping_methods
    dependency = <<~RBS
      class ::Owner
        def same: () -> ::String
        def added: () -> ::Integer
      end
    RBS
    linked, report = DependencyComposition.link(APPLICATION, dependency)
    assert_equal 1, linked.scan("def same:").size
    assert_equal 1, linked.scan("def added:").size
    assert_equal({ application_methods: 1, dependency_methods: 2, identical_duplicates: [["::Owner", :instance, "same"]],
      combined_methods: 2 }, report)
  end

  def test_rejects_different_types_or_visibility_for_the_same_method
    wrong_type = APPLICATION.sub("::String", "::Integer")
    private_method = APPLICATION.sub("  def same:", "  private\n  def same:")
    [wrong_type, private_method].each do |signature|
      error = assert_raises(RuntimeError) { DependencyComposition.link(APPLICATION, signature) }
      assert_includes error.message, "::Owner instance same"
    end
  end

  def test_counts_generic_readers_and_checks_reopenings
    dependency = <<~RBS
      class ::Box[A]
        def self.new: [T] (T) -> ::Box[T]
        attr_reader value: A
      end
    RBS
    app = "class ::Box[A]\n  attr_reader value: A\nend\n"
    linked, report = DependencyComposition.link(app, dependency)
    assert_equal 2, report.fetch(:combined_methods)
    assert_equal [["::Box", :instance, "value"]], report.fetch(:identical_duplicates)
    assert_equal 1, linked.scan("attr_reader value:").size

    error = assert_raises(RuntimeError) { DependencyComposition.link("class ::Box\nend\n", dependency) }
    assert_includes error.message, "Incompatible generic dependency declarations: ::Box"
  end

  def test_bundle_for_another_lock_is_rejected_before_archive_use
    Dir.mktmpdir do |directory|
      Dir.mkdir(File.join(directory, "sig"))
      %w[source.json runtime.json].each { File.write(File.join(directory, _1), '{"lock":"another"}') }
      File.write(File.join(directory, "sig/evidence.json"), "{}")
      File.write(File.join(directory, "sig/readers.rbs"), "")
      error = assert_raises(RuntimeError) { DependencyComposition.bundle(directory, "different lock bytes", directory) }
      assert_match(/different Gemfile.lock/, error.message)
    end
  end

  def test_links_a_newly_checkable_call_to_its_untyped_runtime_observation
    location = { path: "app/service.rb", line: 5, column: 12 }
    before = [location.merge(id: "Sigfactory::UntypedCall")]
    after = [location.merge(id: "Ruby::NoMethod", message: "Type `singleton(::Rails)` does not have method `application`")]
    observed = { "owner" => "Rails", "singleton" => true, "name" => "application",
      "active" => true, "gem" => "railties", "path" => "lib/rails.rb", "line" => 44 }
    gaps = DependencyComposition.observed_coverage_gaps(before, after, [observed])
    assert_equal [after.first], gaps.map { _1.fetch(:diagnostic) }
    assert_equal [observed.except("active")], gaps.map { _1.fetch(:observation) }
    assert_empty DependencyComposition.observed_coverage_gaps(before, after, [observed.merge("active" => false)])
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "isolated_dependency"

class IsolatedDependencyTest < Minitest::Test
  def test_only_conformanceable_evidence_enters_the_isolated_run
    assert_equal :projections, IsolatedDependency.conformance_kind({ "projection" => 0 })
    assert_equal :indices, IsolatedDependency.conformance_kind({ "indexed" => { "slot" => 0 } })
    assert_equal :literals, IsolatedDependency.conformance_kind({ "type" => "::Integer" })
    assert_nil IsolatedDependency.conformance_kind({ "type" => "::Integer", "constant" => "LIMIT" })
    assert_nil IsolatedDependency.conformance_kind({ "type" => "bool" })
    assert_nil IsolatedDependency.conformance_kind(nil)
  end

  def test_wrong_locked_version_rejected_before_activation
    inventory = [{ "name" => "parser", "id" => "parser-0.0.0", "sha256" => "checked" }]
    error = assert_raises(RuntimeError) { IsolatedDependency.versions(inventory, ["parser"]) }
    assert_equal "Wrong version of parser", error.message
  end

  def test_activation_only_entry_does_not_require_a_lib_directory
    assert_empty IsolatedDependency.entry_files("example-meta-gem", [])
    assert_raises(RuntimeError) { IsolatedDependency.entry_files("example-meta-gem", "entry") }
  end

  def test_transitive_selection_requires_a_new_ruby_feature
    before = { "verifier" => ["lib/verifier.rb"], "root" => [], "support" => ["lib/support.rb"], "native" => [] }
    after = { "verifier" => ["lib/verifier.rb"], "root" => ["lib/root.rb"],
      "support" => ["lib/support.rb", "lib/support/helpers.rb"], "native" => ["lib/native.so"] }
    assert_equal({ "support" => ["lib/support/helpers.rb"] }, IsolatedDependency.transitive_loads(["root"], before, after))
  end

  def test_cross_origin_prepend_blocks_an_unobserved_result
    base = Class.new { def status = false }
    subclass = Class.new(base)
    patch = Module.new { def status = :replacement }
    subclass.prepend(patch)
    key = ["one", "lib/base.rb", "Base", false, "status"]
    source = { key => [{ "parameters" => [], "evidence" => { "type" => "false" } }] }
    readers = { matched: [key], widened: [] }
    scopes = { base => ["Base", false], subclass => ["Subclass", false], patch => ["Patch", false] }

    assert_equal :replacement, subclass.new.status
    gaps = DependencyObservation.dispatch_gaps(readers, source, scopes)
    assert_equal "unknown override", gaps.first.fetch(:gaps).first.fetch(:reason)
    assert_equal ["Patch", false], gaps.first.fetch(:gaps).first.fetch(:target)
  end

  def test_installed_source_index_tracks_replaced_content
    Dir.mktmpdir do |directory|
      path = File.join(directory, "reader.rb")
      File.write(path, "def read = 1\n")
      digest, names = ProjectionConformance.source_index(path)
      assert_equal "def read = 1", names.fetch(["read", 1]).first.slice
      File.write(path, "def read = 100\n")
      updated, new_names = ProjectionConformance.source_index(path)
      refute_equal digest, updated
      assert_equal "def read = 100", new_names.fetch(["read", 1]).first.slice
    end
  end
end

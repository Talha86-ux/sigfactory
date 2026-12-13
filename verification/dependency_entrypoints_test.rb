# frozen_string_literal: true

require "minitest/autorun"
require_relative "dependency_entrypoints"

class DependencyEntrypointsTest < Minitest::Test
  def test_suggests_unseen_files_without_resuggesting_loaded_or_replaced_methods
    runtime = {
      "scope" => { "entries" => { "sample" => ["sample"] }, "loaded_features" => { "sample" => ["lib/sample/already.rb"] } },
      "observed" => [{
        "gem" => "sample", "path" => "lib/sample/replacement.rb", "owner" => "Sample", "singleton" => true,
        "name" => "replaced", "active" => true
      }]
    }
    sources = [["lib/sample/new.rb", "one"], ["lib/sample/new.rb", "two"],
      ["lib/sample/already.rb", "existing"], ["lib/sample/old.rb", "replaced"], ["support/entry.rb", "outside"]]
    methods = sources.map do |path, method|
      { "path" => path, "owner" => "Sample", "singleton" => true, "name" => method, "evidence" => {} }
    end
    rejected = sources.map do |path, method|
      { "key" => ["sample", path, "Sample", true, method], "reason" => DependencyEntrypoints::UNMATCHED }
    end
    result = DependencyEntrypoints.render(runtime, { "rejected" => rejected },
      { "gems" => [{ "name" => "sample", "methods" => methods }] })
    assert_equal [["sample/new", 2]], result.fetch(:suggestions).map { _1.values_at(:entry, :candidates) }
    assert_equal({ "no Ruby entry path" => 1, "same method already observed" => 1, "source file already observed" => 1 },
      result.fetch(:withheld))
  end

  def test_storage_suggestions_require_a_matching_archived_candidate_in_an_unseen_file
    available = { "owner" => "Sample::Available", "path" => "lib/sample/available.rb", "constructor" => 3, "sha256" => "first" }
    loaded = available.merge("owner" => "Sample::Loaded", "path" => "lib/sample/loaded.rb", "sha256" => "second")
    source = { "gems" => [{ "name" => "sample", "methods" => [], "stored" => [available, loaded] }] }
    runtime = { "scope" => { "entries" => { "sample" => ["sample"] }, "loaded_features" => { "sample" => [loaded.fetch("path")] } },
      "observed" => [], "stored" => [available, loaded].map { _1.merge("gem" => "sample", "rejection" => "no active class") } }
    result = DependencyEntrypoints.render(runtime, { "rejected" => [] }, source).fetch(:storage)
    assert_equal ["sample/available"], result.fetch(:suggestions).map { _1.fetch(:entry) }
    assert_equal({ "source file already observed" => 1 }, result.fetch(:withheld))
    runtime.fetch("stored").first["sha256"] = "different"
    assert_raises(RuntimeError) { DependencyEntrypoints.render(runtime, { "rejected" => [] }, source) }
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require_relative "dependency_preflight"

class DependencyPreflightTest < Minitest::Test
  def test_scans_direct_loads_in_eager_bodies
    source = <<~RUBY
      require "first"
      module Example
        gem "driver", "~> 2.0"
        require_relative "support"
        def method
          require "later"
        end
      end
      require library
      require "conditional" if enabled
    RUBY
    rows = DependencyPreflight.requirements(source)
    assert_equal %i[require gem require_relative require], rows.map { _1.fetch(:kind) }
    assert_equal ["first", "driver", "support"], rows.filter_map { _1[:name] }
    assert_equal "dynamic", rows.last.fetch(:status)
  end

  def test_does_not_treat_a_cached_incompatible_platform_as_available
    packages = { "driver" => { id: "driver-2.1-x86_64-linux-musl", version: Gem::Version.new("2.1"), compatible: false } }
    current = { name: "example", path: "lib/example.rb" }
    feature = { kind: :require, name: "driver" }
    features = { "driver" => [{ package: "driver", path: "lib/driver.rb" }] }
    result = DependencyPreflight.resolve(feature, current, packages, features, {})
    assert_equal "incompatible platform", result.fetch(:status)
    assert_equal "driver-2.1-x86_64-linux-musl", result.fetch(:locked_id)
  end

  def test_checks_locked_versions_and_relative_paths
    packages = { "driver" => { id: "driver-2.1", version: Gem::Version.new("2.1"), compatible: true,
      files: { "lib/support.rb" => true } } }
    active = { "driver" => "driver-2.1" }
    current = { name: "driver", path: "lib/driver.rb" }
    versioned = { kind: :gem, name: "driver", constraints: [">= 3"] }
    relative = { kind: :require_relative, name: "support" }
    assert_equal "locked version outside requirement", DependencyPreflight.resolve(versioned, current, packages, {}, active).fetch(:status)
    assert_equal "available", DependencyPreflight.resolve(relative, current, packages, {}, active).fetch(:status)
    changed = relative.merge(name: "../missing")
    assert_equal "relative source missing", DependencyPreflight.resolve(changed, current, packages, {}, active).fetch(:status)
  end

  def test_prefers_an_exact_direct_entry_and_reports_other_cases
    sources = { "lib/sample-gem.rb" => "require 'missing'", "lib/sample_gem.rb" => "" }
    packages = { "sample-gem" => { compatible: true, bodies: sources }, "other" => { compatible: false } }
    features = sources.keys.to_h do |path|
      [path.delete_prefix("lib/").delete_suffix(".rb"), [{ package: "sample-gem", path: }]]
    end
    rows = DependencyPreflight.direct_entries(%w[sample-gem other absent], packages, features, {})
    assert_equal "sample-gem", rows.first.fetch(:entry)
    assert_equal "feature absent from verified archives and Ruby", rows.first.fetch(:requirements).first.fetch(:status)
    assert_equal ["conventional Ruby entry", "incompatible platform", "no verified archive"], rows.map { _1.fetch(:status) }
  end
end

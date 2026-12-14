# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "archive_dependency"

class ArchiveDependencyTest < Minitest::Test
  def archive(cache, name, version, requires: {})
    spec = Gem::Specification.new do |metadata|
      metadata.name = name
      metadata.version = version
      metadata.summary = "Dependency conformance fixture"
      metadata.authors = ["Rail Fixture"]
      requires.each { |gem, constraint| metadata.add_dependency(gem, constraint) }
    end
    path = File.join(cache, "#{spec.full_name}.gem")
    capture_io { Gem::Package.build(spec, true, false, path) }
    { "name" => name, "id" => spec.full_name, "sha256" => Digest::SHA256.file(path).hexdigest }
  end

  def test_verifies_and_orders_dependency_closure
    Dir.mktmpdir do |cache|
      child = archive(cache, "example-leaf", "2.0")
      root = archive(cache, "example-root", "1.0", requires: { "example-leaf" => ">= 2" })
      rows = { "example-root" => root, "example-leaf" => child }
      assert_equal %w[example-leaf example-root], ArchiveDependency.closure(["example-root"], rows, cache).keys
      assert_raises(RuntimeError) { ArchiveDependency.verified_archive(child.merge("sha256" => "invalid"), cache) }
      old = archive(cache, "example-leaf", "1.0")
      error = assert_raises(RuntimeError) do
        ArchiveDependency.closure(["example-root"], rows.merge("example-leaf" => old), cache)
      end
      assert_match(/does not satisfy/, error.message)
    end
  end
end

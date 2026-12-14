# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "declared_in"

# Each case writes a folder with a Steepfile and signatures, hands a gap
# written by hand, and reads where the folder declares each name of it.
class DeclaredInTest < Minitest::Test
  # A folder of the collection sits at `.gem_rbs_collection/<gem>/<version>/`,
  # so a signature folder of that shape stands in for an installed one here,
  # where no test may reach the network.
  STEEPFILE = <<~STEEP
    target :app do
      disable_collection
      library "uri"
      signature "sig", ".gem_rbs_collection/paper/1.0"
      check "app"
    end
  STEEP

  OWN = <<~RBS
    class Shelf
      def first: () -> String
      def self.open: () -> Shelf
    end
  RBS

  PAPER = <<~RBS
    module Paper
      class Sheet
        def fold: () -> Sheet
      end
    end
  RBS

  def gap(rows, results = [])
    list = ->(found) { found.map { |name, calls| { "name" => name, "calls" => calls } } }
    { "only" => { "known" => { "by_origin" => list.call(rows), "results_by_declaration" => list.call(results) } } }
  end

  def read(rows, results = [], top: 20)
    Dir.mktmpdir do |root|
      { "Steepfile" => STEEPFILE, "sig/shelf.rbs" => OWN, ".gem_rbs_collection/paper/1.0/paper.rbs" => PAPER }.each do |path, text|
        FileUtils.mkdir_p(File.dirname(File.join(root, path)))
        File.write(File.join(root, path), text)
      end
      DeclaredIn.read(gap(rows, results), "known", root, top: top)
    end
  end

  def test_a_method_counts_under_the_place_that_declares_it
    found = read([["::Shelf#first", 4], ["::Shelf.open", 1], ["::Paper::Sheet#fold", 3], ["::Integer#+", 2]]).fetch("by_origin")

    assert_equal({ "own" => 5, "collection" => 3, "core" => 2 }, found.transform_values { _1[:calls] })
    assert_equal({ "paper" => 3 }, found.fetch("collection")[:libraries])
    assert_equal [{ name: "::Shelf#first", calls: 4 }, { name: "::Shelf.open", calls: 1 }], found.fetch("own")[:top]
  end

  def test_a_constant_counts_under_the_place_that_declares_it
    found = read([["(constant URI)", 6], ["(constant URI) (block parameter)", 1], ["(constant Paper::Sheet)", 2]]).fetch("by_origin")

    assert_equal({ "standard library" => 7, "collection" => 2 }, found.transform_values { _1[:calls] })
    assert_equal({ "uri" => 7 }, found.fetch("standard library")[:libraries])
  end

  def test_what_no_signature_declares_is_not_a_declaration
    found = read([["(local variable)", 3], ["(constant Nowhere)", 1], ["::Shelf#gone", 1], ["::Nowhere#first", 1]]).fetch("by_origin")

    assert_equal({ "not a declaration" => 6 }, found.transform_values { _1[:calls] })
  end

  def test_each_list_of_the_gap_is_read_and_the_report_names_the_libraries
    result = read([["::Paper::Sheet#fold", 3]], [["::Shelf#first", 2]], top: 1)

    assert_equal %w[by_origin results_by_declaration], result.keys
    assert_equal({ "own" => 2 }, result.fetch("results_by_declaration").transform_values { _1[:calls] })
    report = DeclaredIn.report(result)
    assert_includes report, "    3  declared in: collection\n         of: paper 3\n             3  ::Paper::Sheet#fold"
    assert_includes report, "    2  declared in: own\n             2  ::Shelf#first"
  end
end

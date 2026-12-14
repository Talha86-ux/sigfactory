# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "open3"
require_relative "call_gap"

# Each case writes the same Ruby files into two folders with different
# signatures, runs scarp in each, and compares the two documents scarp wrote.
class CallGapTest < Minitest::Test
  STEEPFILE = <<~STEEP
    target :app do
      disable_collection
      signature "sig"
      check %s
    end
  STEEP

  SHELF = <<~RUBY
    class Shelf
      def self.open = new
      def first = "tea"
      def all = ["tea"]
    end
  RUBY

  KNOWN = <<~RBS
    class Shelf
      def self.open: () -> Shelf
      def first: () -> String
      def all: () -> Array[String]
      def label: (String) -> String
    end
    class Depot
      def self.count: () -> Integer
    end
  RBS

  # What a surface with no types says of the same class: the method is
  # there with its shape, and nothing is known of what it gives.
  SURFACE = <<~RBS
    class Shelf
      def self.open: () -> Shelf
      def first: () -> untyped
    def all: () -> untyped
    def label: (untyped) -> untyped
    end
  RBS

  def setup
    require "scarp"
    skip "scarp has no binary for this platform" unless File.executable?(Scarp.executable)
  rescue LoadError, Scarp::Error
    skip "scarp is not installed"
  end

  def document(dir, sources, signature, checked: %w[app lib test])
    FileUtils.mkdir_p(dir)
    sources.merge("Steepfile" => format(STEEPFILE, checked.map(&:dump).join(", ")), "sig/shelf.rbs" => signature).each do |path, text|
      FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
      File.write(File.join(dir, path), text)
    end
    output = File.join(dir, "calls.json")
    _, err, status = Open3.capture3(Scarp.command_env, Scarp.executable, "check", "--format=json", "--calls", "--output=#{output}", chdir: dir)
    raise err unless [0, 1].include?(status.exitstatus)

    CallGap.read(output)
  end

  def compare(sources, right_checked: %w[app lib test], text: true, **options)
    Dir.mktmpdir do |dir|
      known = CallGap::Side.new("known", document("#{dir}/known", sources, KNOWN))
      surface = CallGap::Side.new("surface", document("#{dir}/surface", sources, SURFACE, checked: right_checked))
      CallGap.compare(known, surface, source: text ? "#{dir}/known" : nil, **options)
    end
  end

  def test_a_call_only_one_side_checks_is_counted_under_its_declaration_and_under_the_call_that_lost_the_type
    result = compare({ "app/shelf.rb" => "#{SHELF}label = Shelf.open.first.upcase\nsize = Shelf.open.first.upcase.size\n" })

    assert_equal 1, result[:files]
    assert_equal({ calls: 8, typed: 8, untyped: 0, with_result: 8, errors: 0, calls_alone: 0 }, result[:sides]["known"])
    assert_equal({ calls: 8, typed: 5, untyped: 3, with_result: 3, errors: 0, calls_alone: 0 }, result[:sides]["surface"])
    only = result[:only]["known"]
    assert_equal 3, only[:calls]
    assert_equal [{ name: "::String#upcase", calls: 2 }, { name: "::String#size", calls: 1 }], only[:by_declaration]
    assert_equal [{ name: "::Shelf#first", calls: 3 }], only[:by_origin]
    assert_equal 2, only[:results]
    assert_equal [{ name: "::Shelf#first", calls: 2 }], only[:results_by_declaration]
    assert_equal 0, result[:only]["surface"][:calls]
    assert_equal 0, result[:only]["surface"][:results]
  end

  def test_a_local_is_followed_to_the_call_it_was_assigned_from
    sources = { "app/shelf.rb" => "#{SHELF}item = Shelf.open.first\nkept = item\nkept.upcase\n" }
    result = compare(sources)

    assert_equal [{ name: "::Shelf#first", calls: 1 }], result[:only]["known"][:by_origin]
    assert_equal [{ name: "::Shelf#first", calls: 1 }], result[:only]["known"][:results_by_declaration]
    assert_equal [{ name: "(local variable)", calls: 1 }], compare(sources, text: false)[:only]["known"][:by_origin]
  end

  def test_a_local_assigned_twice_is_followed_to_the_assignment_before_the_read
    result = compare({ "app/shelf.rb" => "#{SHELF}item = Shelf.open.all\nitem.size\nitem = Shelf.open.first\nitem.upcase\n" })

    assert_equal [{ name: "::Shelf#all", calls: 1 }, { name: "::Shelf#first", calls: 1 }], result[:only]["known"][:by_origin]
  end

  def test_a_block_parameter_is_followed_to_the_call_that_lost_the_type_before_the_block
    result = compare({ "app/shelf.rb" => "#{SHELF}Shelf.open.all.each do |item|\n  item.upcase\nend\n" })

    assert_equal [{ name: "::Shelf#all", calls: 1 }, { name: "::Shelf#all (block parameter)", calls: 1 }], result[:only]["known"][:by_origin]
  end

  def test_a_method_parameter_ends_the_search
    result = compare({ "app/shelf.rb" => "#{SHELF}class Shelf\n  def label(item) = item.upcase\nend\n" })

    assert_equal [{ name: "(parameter)", calls: 1 }], result[:only]["known"][:by_origin]
  end

  def test_a_constant_one_side_does_not_declare_is_named_by_its_text
    result = compare({ "app/shelf.rb" => "#{SHELF}Depot.count.succ\n" })

    only = result[:only]["known"]
    assert_equal [{ name: "::Depot.count", calls: 1 }, { name: "::Integer#succ", calls: 1 }], only[:by_declaration]
    assert_equal [{ name: "(constant Depot)", calls: 2 }], only[:by_origin]
  end

  def test_an_error_only_one_side_reports_is_listed_with_its_place
    result = compare({ "app/shelf.rb" => "#{SHELF}Shelf.open.first.shelve\n" })

    assert_equal 1, result[:only]["known"][:errors]
    assert_equal [{ name: "Ruby::NoMethod", calls: 1 }], result[:only]["known"][:errors_by_code]
    listed = result[:only]["known"][:error_list].first
    assert_equal ["app/shelf.rb", 6, "Ruby::NoMethod"], listed.values_at(:path, :line, :code)
    assert_equal 0, result[:only]["surface"][:errors]
  end

  def test_only_files_under_the_named_folders_that_both_sides_read_are_compared
    sources = { "app/shelf.rb" => "#{SHELF}Shelf.open.first.upcase\n", "lib/stock.rb" => "Shelf.open.first.upcase\n",
                "test/shelf_test.rb" => "Shelf.open.first.upcase\n" }
    both = compare(sources)
    assert_equal 2, both[:files]
    assert_equal 2, both[:only]["known"][:calls]

    one = compare(sources, right_checked: %w[app test])
    assert_equal 1, one[:files]
    assert_equal({ "known" => [], "surface" => ["lib/stock.rb"] }, one[:unread])
    assert_equal 1, one[:only]["known"][:calls]

    assert_equal 3, compare(sources, under: %w[app lib test])[:files]
  end

  def test_the_report_names_both_sides_and_the_top_declarations
    result = compare({ "app/shelf.rb" => "#{SHELF}label = Shelf.open.first.upcase\n" })
    text = CallGap.report(result)

    assert_includes text, "1 files under app, lib that both sides read"
    assert_includes text, "known: 4 calls, 4 typed (100.0%)"
    assert_includes text, "only known checks 1 calls"
    assert_includes text, "    1  ::Shelf#first"
  end
end

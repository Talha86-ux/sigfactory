# frozen_string_literal: true

# What the contract reads from fixtures and setups, and what it writes for
# a made-up application. Paths where an assignment may be skipped, or
# where the lookup result cannot be tied to the chosen fixture, give no
# type.

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "../../../contract_case"
require_relative "flow"

class FlowTest < Minitest::Test
  include Contracts::ContractCase

  Flow = Contracts::Flow

  def setup_rows(body)
    node = PortableSchema.parse("class Sample\n setup do\n#{body}\nend\nend").first
    fixtures = { "parcels" => { labels: ["small"], owner: "Parcel" } }
    models = {
      "Parcel" => { associations: [{ kind: :has_many, name: "stamps", type: "Rows", target: "Stamp" }] },
      "Stamp" => { owner: "Stamp", columns: [{ name: "code", type: "::String?" }] }
    }
    Flow.setup(node, fixtures, models)
  end

  def test_labels_are_syntax_only
    assert_equal %w[small big], Flow.labels("small:\n  at: <%= Time.now %>\nbig:\n  count: 2\n")
    assert_empty Flow.labels("<%= name %>:\n  count: 2\n")
    assert_empty Flow.labels("small: {}\nsmall: {}\n")
    assert_empty Flow.labels("_fixture: {}\nsmall: {}\n")
  end

  def test_all_fixtures_in_either_spelling_of_the_test_case
    assert Flow.all_fixtures?("module ActiveSupport\n  class TestCase\n    fixtures :all\n  end\nend\n")
    assert Flow.all_fixtures?("class ActiveSupport::TestCase\n  fixtures :all\nend\n")
    refute Flow.all_fixtures?("class ActiveSupport::TestCase\n  fixtures :parcels\nend\n")
    refute Flow.all_fixtures?("class TestCase\n  fixtures :all\nend\n")
  end

  def test_loose_fixtures_name_every_set_by_its_path
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p("#{dir}/test/fixtures/post")
      File.write("#{dir}/test/fixtures/parcels.yml", "small:\n  size: 1\n")
      File.write("#{dir}/test/fixtures/post/crates.yml", "big:\n  size: 2\n")
      File.write("#{dir}/test/fixtures/notes.yml", "<% 3.times do |i| %>\nnote_<%= i %>:\n  body: x\n<% end %>\n")
      asked = JSON.parse(JSON.generate(Flow.asked(dir))).fetch(Flow::FIXTURES)
      assert_equal({ "notes" => [], "post_crates" => ["big"] }, Flow.loose_fixtures(asked, { "parcels" => {} }))
    end
  end

  def test_a_fixture_file_that_leads_out_of_the_application_stops_the_run
    Dir.mktmpdir do |outside|
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p("#{dir}/test/fixtures")
        File.write("#{outside}/parcels.yml", "small:\n  size: 1\n")
        File.symlink("#{outside}/parcels.yml", "#{dir}/test/fixtures/parcels.yml")
        assert_raises(RuntimeError) { Flow.asked(dir) }
      end
    end
  end

  def test_lookup_result
    rows = setup_rows(<<~RUBY)
      @parcel = parcels(:small)
      @stamp = @parcel.stamps.find_by!(code: "a")
      @maybe = Stamp.find_by(code: "a")
      @unknown = @parcel.stamps.find_by!(missing: 1)
    RUBY
    assert_equal "Parcel", rows.fetch(:@parcel)[:owner]
    assert_equal "Stamp", rows.fetch(:@stamp)[:owner]
    refute rows.fetch(:@stamp)[:optional]
    assert rows.fetch(:@maybe)[:optional]
    refute rows.key?(:@unknown)
  end

  def test_skip_ambiguous_setup
    ["@parcel = parcels(:missing)", "@parcel = parcels(:small, :small)", "@parcel = parcels(:small) if cond",
     "@parcel = parcels(:small); @parcel = nil", "next if cond; @parcel = parcels(:small)",
     "@parcel = parcels(:small); @parcel ||= other"].each { assert_empty setup_rows(_1) }
  end

  def test_filter_requires_a_block_and_no_early_exit
    model = { associations: [{ name: "stamps", kind: :has_many, target: "Stamp", type: "Rows" }] }
    examples = ["stamps.select", "stamps.select(&nil)", "stamps.select { break 1 }", "stamps.reject { return 2 }"]
    examples.each do |expr|
      node = PortableSchema.parse("def chosen = #{expr}").first
      assert_nil PortableReturns.extract(node, model, { "Stamp" => {} })
    end
    node = PortableSchema.parse("def chosen = stamps.select(&:active)").first
    assert_equal "::Array[::Stamp]", PortableReturns.extract(node, model, { "Stamp" => {} })[:type]
  end

  PARCEL = { owner: "Parcel", table: "parcels", associations: [], blocked: [],
             columns: [{ name: "code", type: "::String?" }] }.freeze
  BEFORE = "class ::Parcel < ::ApplicationRecord\nend\nclass ::ParcelTest\nend\n"
  FILES = {
    "app/models/parcel.rb" => "class Parcel < ApplicationRecord\nend\n",
    "test/test_helper.rb" => "class ActiveSupport::TestCase\n  fixtures :all\nend\n",
    "test/models/parcel_test.rb" => "class ParcelTest < ActiveSupport::TestCase\n  setup do\n    @parcel = parcels(:small)\n  end\nend\n"
  }.freeze
  WRITTEN = <<~RBS
    class ::Parcel < ::ApplicationRecord
      def reload: () -> self
      def self.find_by: (code: ::String?) -> ::Parcel?
      def self.find_by!: (code: ::String?) -> ::Parcel
    end
    class ::ParcelTest
    end
    class ::ActiveSupport::TestCase
      def parcels: ((:small | :big | ::String)) -> ::Parcel
        | () -> ::Array[::Parcel]
        | ((:small | :big | ::String), (:small | :big | ::String), *(:small | :big | ::String)) -> ::Array[::Parcel]
    end
    class ::ParcelTest
      @parcel: ::Parcel
    end
  RBS

  # A model, its fixtures, and a test whose setup reads one: the members
  # go inside the model's class, and the rest opens classes again.
  def test_a_model_with_fixtures_and_a_setup
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p("#{root}/test/fixtures")
      File.write("#{root}/test/fixtures/parcels.yml", "small:\n  code: a\nbig:\n  code: b\n")
      report = { models: [PARCEL], contracts: { assertions: { classes: [{ name: "ParcelTest", path: "test/models/parcel_test.rb", line: 1 }] } } }
      text, written = written("flow", text: BEFORE, files: FILES, report:, root:, sources: {}, seen: {})
      assert_equal WRITTEN, text
      assert_equal({ :@parcel => { via: "fixture", table: "parcels", key: "small", owner: "Parcel", optional: false, line: 3 } },
        written[:bindings]["ParcelTest"])
      assert_equal %w[small big], written[:fixtures]["parcels"][:labels]
      assert_equal({ "Parcel" => "code" }, written[:keys])
    end
  end

  def test_an_overridden_finder_ends_the_run
    files = FILES.merge("app/models/parcel.rb" => "class Parcel < ApplicationRecord\n  def self.find_by(*) = nil\nend\n")
    Dir.mktmpdir do |root|
      report = { models: [PARCEL], contracts: { assertions: { classes: [] } } }
      error = assert_raises(RuntimeError) { written("flow", text: BEFORE, files:, report:, root:, sources: {}, seen: {}) }
      assert_equal "Overridden finder", error.message
    end
  end
end

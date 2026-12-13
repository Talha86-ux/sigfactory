# frozen_string_literal: true

# Reject paths where an assignment may be skipped or where the lookup
# result cannot be attributed to the selected fixture.
require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "portable_flow"

class PortableFlowTest < Minitest::Test
  def setup_rows(body)
    node = PortableSchema.parse("class Sample\n setup do\n#{body}\nend\nend").first
    fixtures = { "boxes" => { labels: ["small"], owner: "Box" } }
    models = {
      "Box" => { associations: [{ kind: :has_many, name: "items", type: "Rows", target: "Item" }] },
      "Item" => { owner: "Item", columns: [{ name: "code", type: "::String?" }] }
    }
    PortableFlow.setup(node, fixtures, models)
  end

  def test_labels_are_syntax_only
    assert_equal %w[small big], PortableFlow.labels("small:\n  at: <%= Time.now %>\nbig:\n  count: 2\n")
    assert_empty PortableFlow.labels("<%= name %>:\n  count: 2\n")
    assert_empty PortableFlow.labels("small: {}\nsmall: {}\n")
    assert_empty PortableFlow.labels("_fixture: {}\nsmall: {}\n")
  end

  def test_all_fixtures_in_either_spelling_of_the_test_case
    assert PortableFlow.all_fixtures?("module ActiveSupport\n  class TestCase\n    fixtures :all\n  end\nend\n")
    assert PortableFlow.all_fixtures?("class ActiveSupport::TestCase\n  fixtures :all\nend\n")
    refute PortableFlow.all_fixtures?("class ActiveSupport::TestCase\n  fixtures :boxes\nend\n")
    refute PortableFlow.all_fixtures?("class TestCase\n  fixtures :all\nend\n")
  end

  def test_loose_fixtures_name_every_set_by_its_path
    Dir.mktmpdir do |dir|
      root = File.realpath(dir)
      FileUtils.mkdir_p("#{root}/test/fixtures/shop")
      File.write("#{root}/test/fixtures/boxes.yml", "small:\n  size: 1\n")
      File.write("#{root}/test/fixtures/shop/crates.yml", "big:\n  size: 2\n")
      File.write("#{root}/test/fixtures/notes.yml", "<% 3.times do |i| %>\nnote_<%= i %>:\n  body: x\n<% end %>\n")
      files = { "test/test_helper.rb" => "class ActiveSupport::TestCase\n  fixtures :all\nend\n" }
      loose = PortableFlow.loose_fixtures(root, files, { "boxes" => {} })
      assert_equal({ "notes" => [], "shop_crates" => ["big"] }, loose)
      assert_empty PortableFlow.loose_fixtures(root, {}, {})
    end
  end

  def test_lookup_result
    rows = setup_rows(<<~RUBY)
      @box = boxes(:small)
      @item = @box.items.find_by!(code: "a")
      @maybe = Item.find_by(code: "a")
      @unknown = @box.items.find_by!(missing: 1)
    RUBY
    assert_equal "Box", rows.fetch(:@box)[:owner]
    assert_equal "Item", rows.fetch(:@item)[:owner]
    refute rows.fetch(:@item)[:optional]
    assert rows.fetch(:@maybe)[:optional]
    refute rows.key?(:@unknown)
  end

  def test_skip_ambiguous_setup
    ["@box = boxes(:missing)", "@box = boxes(:small, :small)", "@box = boxes(:small) if cond",
     "@box = boxes(:small); @box = nil", "next if cond; @box = boxes(:small)",
     "@box = boxes(:small); @box ||= other"].each { assert_empty setup_rows(_1) }
  end

  def test_filter_requires_a_block_and_no_early_exit
    model = { associations: [{ name: "items", kind: :has_many, target: "Item", type: "Rows" }] }
    examples = ["items.select", "items.select(&nil)", "items.select { break 1 }", "items.reject { return 2 }"]
    examples.each do |expr|
      node = PortableSchema.parse("def chosen = #{expr}").first
      assert_nil PortableReturns.extract(node, model, { "Item" => {} })
    end
    node = PortableSchema.parse("def chosen = items.select(&:active)").first
    assert_equal "::Array[::Item]", PortableReturns.extract(node, model, { "Item" => {} })[:type]
  end
end

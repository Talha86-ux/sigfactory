# frozen_string_literal: true

# Checks the sets of reasons on made-up verdicts, without asking tydy.
require "minitest/autorun"
require "hegel"
require_relative "refusal_sets"

class RefusalSetsTest < Minitest::Test
  include Hegel::Syntax::Methods

  UNTYPED = "the receiver is untyped, so the call may reach ::Parcel#price"
  TEMPLATE = "a template names price, and the type checker does not read templates"
  LITERAL = "send(:price) names the method by a literal"
  REASONS = [UNTYPED, TEMPLATE, LITERAL, "the call goes through the interface ::Parcel::_Record#price, and an object of ::Parcel may stand behind it"].freeze

  def answer(target, rows, causes = {}, renamable: false)
    Renamable::Answer.new(target:, renamable:, blockers: rows, assumptions: [], causes:)
  end

  def row(reason, line = 1) = { "reason" => reason, "path" => "app/views/parcels/show.html.erb", "line" => line }

  def test_a_method_counts_once_under_the_whole_set_and_frees_only_with_one_kind
    untyped = row(UNTYPED)
    counts = RefusalSets.count([
      answer("::Parcel#price", [untyped, row(TEMPLATE)], { untyped => "instance variable @parcel of ::ParcelsController" }),
      answer("::Parcel#weight", [row(UNTYPED, 2)], { row(UNTYPED, 2) => "instance variable @parcel of ::ParcelsController" }),
      answer("::Parcel#label", [row(LITERAL)]),
      answer("::Parcel#size", [], renamable: true)
    ])
    assert_equal 3, counts["refused"]
    assert_equal({ "no type" => 1, "no type + template" => 1, "literal name" => 1 }, counts["sets"].transform_values { _1["methods"] })
    assert_equal({ "literal name" => 1, "no type" => 1 }, counts["freed_if_one_kind_went_away"])
    assert_equal({ "instance variable @parcel of ::ParcelsController" => { "frees" => 1, "blocks" => 2 } }, counts["no_type_roots"])
    assert_equal({ "frees" => 1, "blocks" => 2 }, counts["instance_variable_roots"]["instance variable @parcel of ::ParcelsController"].transform_values { _1.is_a?(Array) ? _1.size : _1 })
  end

def test_every_app_method_root_is_listed_with_the_methods_it_blocks
  rows = (1..20).map { row(UNTYPED, _1) }
  answers = rows.each_with_index.map { |r, i| answer("::Parcel#m#{i}", [r], { r => "instance variable @v#{i} of ::ParcelsController" }) }
  app = row(UNTYPED, 30)
  answers << answer("::Parcel#price", [app, row(TEMPLATE)], { app => "app method ::Parcel#cost returns untyped" })
  counts = RefusalSets.count(answers, top: 15)
  refute counts["no_type_roots"].key?("app method ::Parcel#cost returns untyped")
  assert_equal({ "app method ::Parcel#cost returns untyped" => { "frees" => 0, "blocks" => ["::Parcel#price"] } }, counts["app_method_roots"])
end

def test_every_parameter_root_is_listed_with_the_methods_it_blocks
  first = row(UNTYPED, 1)
  second = row(UNTYPED, 2)
  answers = [answer("::Parcel#weight", [first], { first => "parameter box of ::Parcel#pack" }),
             answer("::Parcel#size", [second, row(TEMPLATE)], { second => "parameter box of ::Parcel#pack" })]
  counts = RefusalSets.count(answers, top: 15)
  assert_equal({ "parameter box of ::Parcel#pack" => { "frees" => 1, "blocks" => ["::Parcel#size", "::Parcel#weight"] } }, counts["parameter_roots"])
  assert_empty counts["app_method_roots"]
  assert_empty counts["instance_variable_roots"]
end

  def test_a_template_place_is_a_call_only_in_the_code_of_the_line
    assert_equal "call", RefusalSets.template_use("<%= parcel.price %>", "price")
    assert_equal "call", RefusalSets.template_use("<% if price(1) %>", "price")
    assert_equal "symbol or string", RefusalSets.template_use("<%= form.label :price %>", "price")
    assert_equal "symbol or string", RefusalSets.template_use('<%= t("price") %>', "price")
    assert_equal "markup only", RefusalSets.template_use('<td class="price"><%= parcel.cost %></td>', "price")
    assert_equal "unknown", RefusalSets.template_use(nil, "price")
  end

  def test_a_method_whose_only_reason_is_templates_is_split_by_its_places
    templates = ->(_path) { "<%= parcel.price %>\n<%= form.label :weight %>\n" }
    counts = RefusalSets.count([answer("::Parcel#price", [row(TEMPLATE, 1)]), answer("::Parcel#weight", [row(TEMPLATE.sub("price", "weight"), 2)])], templates:)
    assert_equal({ "methods" => 2, "every place a call" => 1, "no place a call" => 1, "some places calls" => 0, "examples with no call" => ["::Parcel#weight"] }, counts["template_only"])
  end

  def test_an_unread_folder_frees_a_method_only_when_it_holds_every_blocker
    unread = ->(path) { { "reason" => "a call of price in a file the type checker did not read", "path" => path, "line" => 1 } }
    counts = RefusalSets.count([
      answer("::Parcel#price", [unread.("test/models/parcel_test.rb"), unread.("spec/parcel_spec.rb")]),
      answer("::Parcel#weight", [unread.("test/models/parcel_test.rb"), unread.("config/routes.rb")]),
      answer("::Parcel#label", [unread.("db/seeds.rb"), row(TEMPLATE)])
    ])
    assert_equal({ "test/ and spec/" => [1, 2], "config/routes.rb" => [0, 1], "db/" => [0, 1] },
                 counts["unread_folders"].transform_values { [_1["frees"], _1["blocks"]] })
    assert_equal "lib/tasks and Rakefile", RefusalSets.folder("Rakefile")
    assert_equal "config/", RefusalSets.folder("config/initializers/devise.rb")
  end

  # Every refused method is in exactly one set, and a method is freed by at
  # most one kind, so the freed ones never outnumber the refused ones.
  def test_the_sets_partition_the_refused_methods
    Hegel.test(test_cases: 50, seed: 7) do |tc|
      kinds = tc.draw(arrays(arrays(integers(min_value: 0, max_value: REASONS.size - 1), min_size: 1, max_size: 4), max_size: 12))
      answers = kinds.each_with_index.map { |picks, index| answer("::Parcel#m#{index}", picks.map { row(REASONS[_1]) }) }
      counts = RefusalSets.count(answers)
      assert_equal answers.size, counts["sets"].values.sum { _1["methods"] }
      assert_equal kinds.count { _1.uniq.one? }, counts["freed_if_one_kind_went_away"].values.sum
    end
  end
end

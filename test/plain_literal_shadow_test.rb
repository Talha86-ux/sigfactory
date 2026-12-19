# frozen_string_literal: true

# Check selector coverage independently of a checker's call selection.
require "test_helper"
require "sigfactory/plain_shadows"
require "sigfactory/receivers"
require "sigfactory/outline"
require "hegel"

class PlainLiteralShadowTest < Minitest::Test
  include Hegel::Syntax::Methods
  Row = Data.define(:path, :line, :owner, :singleton)
  Call = Data.define(:path, :line, :kind, :receiver, :receiver_type, :name)

  def held(statement, selector, owner = "Child")
    text = "class Box\n  #{statement}\n  def read = #{selector}\nend"
    hierarchy = Sigfactory::Receivers.hierarchy(parents: { "Box" => nil, "Child" => "Box", "Other" => nil },
                                                modules: Set.new, mixins: {})
    shadows = Sigfactory::PlainShadows.new({ "box.rb" => text }, hierarchy)
    rows = [Row.new("box.rb", 3, "::#{owner}", false)]
    calls = [Call.new("box.rb", 3, "typed", nil, "self", selector)]
    reasons, lines = shadows.affected(rows, calls)
    assert_equal reasons.key?(["box.rb", 3]), lines.include?(["box.rb", 3])
    !reasons.empty?
  end

  def test_literal_symbols_only_hold_their_selectors
    Hegel.test(test_cases: 32, seed: 42) do |tc|
      list = tc.draw(sampled_from(["%i[price tax]", "[:price, :tax]", "%i[price tax].freeze"]))
      define = tc.draw(sampled_from(["define_method(key) { 2 }", "alias_method key, :amount"]))
      selector = tc.draw(sampled_from(%w[price tax unrelated]))
      assert_equal selector != "unrelated", held("#{list}.each { |key| #{define} }", selector)
    end
  end

  def test_unbounded_neighbors
    [
      "names.each { |key| define_method(key) { 1 } }",
      "[:tax, other].each { |key| define_method(key) { 1 } }",
      "%i[tax].each { |key| key = :price; define_method(key) { 1 } }",
      "%i[tax].each { |key| alias_method transform(key), :other }",
      "%i[tax].each { |key| nested { |key| define_method(key) { 1 } } }",
      "%i[tax].each { |key| define_method(key) { define_method(other) { 1 } } }"
    ].each { |statement| assert held(statement, "price"), statement }
    refute held("names.each { |key| define_method(key) { 1 } }", "price", "Other")
  end

  def test_open_middle_still_holds_every_matching_name
    [
      ['alias_method "on_#{id}", original', "on_", "other"],
      ['define_method(:"#{id}?") { true }', "ready?", "ready"],
      ['define_method("set_#{id}!") { 0 }', "set_x!", "set_x"],
      ['define_method("#{id}") { 0 }', "other", nil],
      ['define_method("#{id}".reverse) { 0 }', "other", nil]
    ].each do |source, hit, miss|
      assert held(source, hit), source
      refute held(source, miss) if miss
    end
    assert held('target.define_method("on_#{id}") { 1 }', "on_x", "Other")
    refute held('target.define_method("on_#{id}") { 1 }', "other", "Other")
    assert held('alias_method "on_#{id}", original; define_method(other) { 0 }', "other")
  end

  def test_recovery_and_real_shadow_in_one_gem
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
      File.write(File.join(root, "lib/probe.rb"), <<~'APP')
        class Events
          %i[add remove].each { |id| alias_method "on_#{id}", :to_s }
          def title = to_s
        end
        class Risk
          %i[to].each { |name| define_method("#{name}_s") { 12 } }
          def title = to_s
        end
        class Parcel
          %i[price tax].each { |key| define_method(key) { 2 } }
          def amount = 1
          def subtotal = amount
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
      types = methods.to_h { |row| [row.values_at("owner", "name"), row["type"]] }
      assert_equal "::String", types.fetch(["::Events", "title"])
      assert_nil types.fetch(["::Risk", "title"])
      assert_equal "::Integer", types.fetch(["::Parcel", "subtotal"])
    end
  end
end

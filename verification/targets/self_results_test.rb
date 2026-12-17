# frozen_string_literal: true

# Check the link between a body diagnostic and its receiver. A value
# returned from a nested block need not be the caller's receiver.
require "minitest/autorun"
require "hegel"
require_relative "own_results"

class SelfResultsTest < Minitest::Test
  include Hegel::Syntax::Methods

  def matches?(text, single: false, position: nil, owner: "::Shelf")
    Dir.mktmpdir do |root|
      path = "app/shelf.rb"
      FileUtils.mkdir_p(File.join(root, "app"))
      File.write(File.join(root, path), text)
      key = single ? "::Shelf.pack" : "::Shelf#pack"
      facts = OwnResults::Source.new(root).defs[key]
      context = { "class_name" => owner, "method_name" => "pack",
                  "self_type" => single ? "singleton(#{owner})" : owner }
      site = { "line" => 2, "column" => position || (single ? 11 : 6) }
      OwnResults.direct_self?(root, key, facts, path, { "context" => context, "start" => site })
    end
  end

  def test_the_method_name_and_owner_must_match
    text = "class Shelf\n  def pack = self\nend"
    assert matches?(text)
    refute matches?(text, position: 7)
    refute matches?(text, owner: "::Order")
    refute matches?(text + "\n" + text)
    refute matches?(text.sub("def pack", "def box.pack"), single: true)
    refute OwnResults.writable?("self")
  end

  def test_only_the_direct_receiver_can_supply_the_result
    Hegel.test(test_cases: 40, seed: 9) do |tc|
      single = tc.draw(integers(min_value: 0, max_value: 1)).zero?
      head = single ? "self.pack" : "pack"
      body = ["items.each { |item| item.label }; self", "items.each { return 1 }; self",
              "item.instance_eval { self }", "return nil if empty?; self",
              "send(:eval, code); self", "other", "self"]
      index = tc.draw(integers(min_value: 0, max_value: body.size - 1))
      assert_equal [0, 6].include?(index), matches?("class Shelf\n  def #{head}; #{body[index]}; end\nend", single:)
    end
  end

  def test_a_round_needs_one_matching_probe_and_an_explicit_switch
    previous = ENV["SIGFACTORY_SELF_RESULTS"]
    Dir.mktmpdir do |work|
      app = File.join(work, "shop")
      FileUtils.mkdir_p("#{app}/app")
      FileUtils.mkdir_p("#{app}/sig/sigfactory")
      File.write("#{app}/app/shelf.rb", "class Shelf\n  def pack = self\nend")
      File.write("#{app}/sig/sigfactory/shelf.rbs", "class ::Shelf\n  def pack: () -> untyped\nend\n")
      diagnostic = {
        "code" => "Ruby::MethodBodyTypeMismatch",
        "header" => "Cannot allow method body have type `self` because declared as type `#{OwnResults::PROBE}`",
        "context" => { "class_name" => "::Shelf", "self_type" => "::Shelf", "method_name" => "pack" },
        "start" => { "line" => 2, "column" => 6 }
      }
      source = OwnResults::Source.new(app)
      runner = OwnResults.dup
      runner.define_singleton_method(:sh) { |*| ["", true] }
      [[nil, 1, false], ["1", 0, false], ["1", 2, false], ["1", 1, true]].each do |switch, count, expected|
        ENV["SIGFACTORY_SELF_RESULTS"] = switch
        runner.define_singleton_method(:scarp) do |*|
          { "files" => [{ "path" => "app/shelf.rb", "diagnostics" => [diagnostic] * count }] }
        end
        runner.round(app, work, source, {}, {}, 1)
        result = File.read("#{app}/sig/own_results/results.rbs")
        assert_equal expected, result.include?("def pack: () -> self")
      end
    end
  ensure
    ENV["SIGFACTORY_SELF_RESULTS"] = previous
  end
end

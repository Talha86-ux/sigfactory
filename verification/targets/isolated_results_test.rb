# frozen_string_literal: true

# A retry must agree with all overloads and preserve every diagnostic
# other than the one mismatch requested by the probe.
require "minitest/autorun"
require "hegel"
require_relative "own_results"
require_relative "isolated_results"

class IsolatedResultsTest < Minitest::Test
  include Hegel::Syntax::Methods
  Retry = OwnResults::IsolatedResults
  PATH = "app/order.rb"

  def candidate(types, body: "update!(code: code)", result: "true")
    Dir.mktmpdir do |app|
      FileUtils.mkdir_p("#{app}/app")
      FileUtils.mkdir_p("#{app}/sig/sigfactory")
      File.write("#{app}/#{PATH}", "class Order\n  def save_code\n    #{body}\n  end\nend\n")
      File.write("#{app}/sig/sigfactory/order.rbs", <<~RBS)
        class ::Order
          def save_code: () -> untyped
          def update!: #{types.join("\n             | ")}
        end
      RBS
      methods, = OwnResults.skeleton(app)
      site = { "start" => { "line" => 3, "column" => 4 }, "end" => { "line" => 3, "column" => 23 } }
      context = { "self_type" => "::Order", "class_name" => "::Order", "method_name" => "save_code" }
      error = site.merge("context" => context, "code" => "Ruby::UnresolvedOverloading")
      call = site.merge("kind" => "typed", "method_name" => "update!", "method_decls" => ["::Order#update!"],
                        "receiver_type" => "self", "self_type" => "::Order", "return_type" => result)
      batch = { "files" => [{ "path" => PATH, "diagnostics" => [error] }] }
      normal = { "files" => [{ "path" => PATH, "calls" => [call] }] }
      Retry.candidates(app, OwnResults::Source.new(app), methods, batch, normal).map(&:first)
    end
  end

  def test_every_order_must_give_the_same_literal
    Hegel.test(test_cases: 32, seed: 11) do |tc|
      result = %w[true false bool untyped][tc.draw(integers(min_value: 0, max_value: 3))]
      types = ["(code: String) -> true", "(Hash[String, String]) -> #{result}"]
      expected = result == "true" ? ["::Order#save_code"] : []
      assert_equal expected, candidate(types)
      assert_equal expected, candidate(types.reverse)
    end
  end

  def test_a_rescue_or_a_different_normal_result_prevents_a_retry
    types = ["(code: String) -> true", "(Hash[String, String]) -> true"]
    assert_empty candidate(types, body: "update!(code: code)\n  rescue\n    false")
    assert_empty candidate(types, result: "untyped")
  end

  def test_the_single_probe_must_add_only_the_requested_mismatch
    name = Prism.parse("def save_code = true").value.statements.body.first.name_loc
    context = { "class_name" => "::Order", "method_name" => "save_code" }
    match = { "context" => context, "code" => "Ruby::MethodBodyTypeMismatch",
              "start" => { "line" => 1, "column" => 4 },
              "header" => "Cannot allow method body have type `true` because declared as type `#{OwnResults::PROBE}`" }
    doc = ->(*rows) { { "files" => [{ "path" => PATH, "diagnostics" => rows }] } }
    old = { "code" => "Ruby::NoMethod" }
    check = ->(*rows) { Retry.confirmed?(doc[old], doc[*rows], PATH, context, name) }
    assert check[match, old]
    refute check[match]
    refute check[match, old, old]
    refute check[match, match, old]
    other = old.merge("header" => "another message")
    pair = ->(a, b) { { "files" => doc[*a]["files"] + doc[*b]["files"] } }
    normal = pair[[other], [old]]
    refute Retry.confirmed?(normal, pair[[old], [match, old]], PATH, context, name)
    assert Retry.confirmed?(normal, pair[[old, match], [other]], PATH, context, name)
    refute Retry.confirmed?(normal, pair[[other, match], [match, old]], PATH, context, name)
    refute check[match.merge("header" => match["header"].sub("true", "false")), old]
  end
end

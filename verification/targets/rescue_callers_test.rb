# frozen_string_literal: true

# Exercise the boundary between the normal rounds and rescued shop
# methods. Fake checker answers let us change a proof in the last check.
require "minitest/autorun"
require "hegel"
require_relative "own_results"
require_relative "rescue_callers"

class RescueCallersTest < Minitest::Test
  include Hegel::Syntax::Methods

  def chain(length, fault = nil)
    previous = ENV["SIGFACTORY_RESCUE_CALLERS"]
    ENV["SIGFACTORY_RESCUE_CALLERS"] = "1"
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p("#{dir}/app")
      FileUtils.mkdir_p("#{dir}/sig/sigfactory")
      lines = length.times.map { |i| "  def step#{i + 1} = step#{i}" }
      File.write("#{dir}/app/cart.rb", <<~RUBY)
        class Cart
          def step0
            total
          rescue
            raise
          end
        #{lines.join("\n")}
        end
      RUBY
      File.write("#{dir}/sig/sigfactory/cart.rbs", "class ::Cart\n  def total: () -> ::Integer\nend\n")
      source = OwnResults::Source.new(dir)
      calls = []
      add = lambda do |node, owner, type|
        at = node.location
        calls << { "kind" => "typed", "method_name" => node.name.to_s,
                   "method_decls" => ["#{owner}##{node.name}"], "return_type" => type,
                   "start" => { "line" => at.start_line, "column" => at.start_character_column },
                   "end" => { "line" => at.end_line, "column" => at.end_character_column } }
      end
      body = source.rescues.fetch("::Cart#step0")
      add.call(body.statements.body.last, "::Cart", "::Integer")
      add.call(body.rescue_clause.statements.body.last, "::Kernel", "bot")
      source.tails.values.each_with_index { |node, i| add.call(node, "::Cart", i.zero? ? "::Integer" : "untyped") }
      file = { "path" => "app/cart.rb", "status" => "typed", "calls" => calls, "diagnostics" => [] }
      trial = { "files" => [file] }
      proof = OwnResults::RescueExits.new(dir, trial).proof("app/cart.rb", body)
      refute_nil proof
      runner = Object.new
      index = 0
      runner.define_singleton_method(:round) do |_, _, _, results, _, _|
        index += 1
        next [0] if index > length

        results["::Cart#step#{index}"] = ["", "::Integer"]
        [1]
      end
      runner.define_singleton_method(:scarp) do |_, output, calls:|
        doc = JSON.parse(JSON.generate(trial))
        checked = doc["files"].first
        checked["calls"].drop(2).each { _1["return_type"] = "::Integer" }
        case fault
        when :diagnostic then checked["diagnostics"] << "unexpected"
        when :raise then checked["calls"][1]["return_type"] = "untyped"
        when :unknown then checked["calls"].last["return_type"] = "untyped"
        when :other then checked["calls"].last["method_decls"] = ["::Other#step0"]
        end
        File.write(output, JSON.generate(doc))
        doc
      end
      OwnResults::RescueCallers.settle(dir, dir, source, { "::Cart#step0" => ["", "::Integer"] }, {},
                                       { "::Cart#step0" => proof }, trial, "#{dir}/after.json", runner: runner)
    end
  ensure
    ENV["SIGFACTORY_RESCUE_CALLERS"] = previous
  end

  def test_only_stable_chains_reach_the_last_round
    Hegel.test(test_cases: 15, seed: 7) do |tc|
      length = tc.draw(integers(min_value: 1, max_value: OwnResults::ROUNDS - 1))
      assert chain(length)
    end
    %i[diagnostic raise unknown other].each { |fault| assert_nil chain(2, fault) }
    error = assert_raises(RuntimeError) { chain(OwnResults::ROUNDS) }
    assert_match(/did not settle/, error.message)
  end
end

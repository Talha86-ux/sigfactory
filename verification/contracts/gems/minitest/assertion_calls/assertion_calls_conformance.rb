# frozen_string_literal: true

# Calls the match and collection assertions on the locked Minitest, with
# the test case of the locked Active Support loaded, as a test of the
# application calls them. It checks that each assertion runs the locked
# method, and hands the contract what each one gave when it passed and
# when it failed.
#
# It runs on the archives: the form installs the locked minitest and
# activesupport, and the locked dependencies of activesupport, for a
# child Ruby, and holds the loaded files to the plan's digests.

require_relative "../../../conformance"

Contracts::Conformance.run("assertion_calls", on: :archives, dependencies_of: %w[activesupport]) do |check|
  require "active_support"
  require "active_support/test_case"

  minitest = File.join(Gem.loaded_specs.fetch("minitest").full_gem_path, "lib/minitest/assertions.rb")
  test = ActiveSupport::TestCase.new("sigfactory_assertion_probe")
  check.holds("each assertion runs the locked Minitest, and assert_no_match is the Rails alias") do
    %i[assert_match assert_empty assert_includes refute_match assert_no_match].all? do |name|
      method = test.method(name)
      method.source_location&.first == minitest &&
        method.owner == (name == :assert_no_match ? ActiveSupport::TestCase : Minitest::Assertions)
    end
  end

  positive = {
    assert_match: [[/x/, "x"], [".", "."]], assert_empty: [[[]]], assert_includes: [[["x"], "x"]],
    assert_no_match: [[".", "x"], [/x/, nil]]
  }
  negative = {
    assert_match: [[/x/, "y"], [".", "x"], [/x/, nil]], assert_empty: [[[1]], [Object.new]],
    assert_includes: [[["x"], "y"]], assert_no_match: [[/x/, "x"], [".", "."]]
  }
  passed = positive.to_h do |name, cases|
    results = cases.map do |args|
      answer = check.observing { test.public_send(name, *args) }
      if answer.instance_of?(MatchData) && answer[0] == args.last
        "matchData"
      elsif answer.equal?(true)
        "passed"
      else
        raise "Unexpected successful assertion #{name}"
      end
    end
    raise "Different successful assertion outcomes" unless results.uniq.one?
    [name, results.first]
  end
  failed = negative.to_h do |name, cases|
    cases.each do |args|
      check.holds("#{name}(#{args.map(&:inspect).join(', ')}) fails") do
        check.observing { test.public_send(name, *args) }
        false
      rescue Minitest::Assertion
        true
      end
    end
    [name, "raised"]
  end
  check.saw(passed:, failed:)
end

# frozen_string_literal: true

# Calls each assertion that the contract types as returning true on the
# locked Minitest and Active Support, with an argument that passes, and
# hands the contract what each gave back. The list comes from the plan:
# the candidates and aliases that the contract's evidence blocks derived
# from the locked files, resolved as the contract resolves them. It also
# checks, on the loaded classes, the structure that the contract reads as
# text, and that a failing assertion raises and gives nothing back.
#
# It runs on the archives: the form installs the locked gems the contract
# stands on, and the locked dependencies of Active Support and Action
# Pack, for a child Ruby, and holds the loaded files to the plan's
# digests. It needs no application and no database.

require_relative "../../../conformance"
require_relative "tails"

# An argument list that passes, for each assertion that a Minitest or an
# Active Support of some version may type. A lock types a subset; an
# assertion that the lock types and this table has no row for stops the
# run, so a new assertion of a new version gets a row here before it is
# typed.
PASSING = {
  assert: -> { [true] },
  assert_equal: -> { [1, 1] },
  assert_instance_of: -> { [String, ""] },
  assert_kind_of: -> { [Numeric, 1] },
  assert_nil: -> { [nil] },
  assert_path_exists: -> { [__dir__] },
  assert_predicate: -> { [[], :empty?] },
  assert_same: -> { [:same, :same] },
  refute: -> { [false] },
  refute_empty: -> { [[1]] },
  refute_equal: -> { [1, 2] },
  refute_includes: -> { [[1], 2] },
  refute_instance_of: -> { [String, 1] },
  refute_kind_of: -> { [String, 1] },
  refute_match: -> { [/x/, "y"] },
  refute_nil: -> { [1] },
  refute_path_exists: -> { [File.join(__dir__, "no such file")] },
  refute_predicate: -> { [[1], :empty?] },
  refute_same: -> { [Object.new, Object.new] },
  assert_not: -> { [nil] },
  assert_not_empty: -> { [[1]] },
  assert_not_equal: -> { [1, 2] },
  assert_not_includes: -> { [[1], 2] },
  assert_not_instance_of: -> { [String, 1] },
  assert_not_kind_of: -> { [String, 1] },
  assert_not_nil: -> { [1] },
  assert_not_predicate: -> { [[1], :empty?] },
  assert_not_same: -> { [Object.new, Object.new] }
}.freeze

Contracts::Conformance.run("assertions", on: :archives, dependencies_of: %w[activesupport actionpack]) do |check|
  require "active_support"
  require "active_support/test_case"
  require "action_controller"
  require "action_controller/test_case"
  require "action_dispatch/testing/integration"

  rows = ->(path, key) { check.sources.fetch(path).fetch(key.to_s).map { |row| row.transform_keys(&:to_sym) } }
  minitest, rails = Contracts::AssertionTails.typed(rows.("lib/minitest/assertions.rb", :candidates),
    rows.("lib/active_support/testing/assertions.rb", :candidates), rows.("lib/active_support/test_case.rb", :aliases))
  typed = minitest.keys + rails.keys
  missing = typed - PASSING.keys
  raise "assertions: no passing argument for #{missing.join(', ')}, which the contract would type" unless missing.empty?

  test = ActiveSupport::TestCase.new("sigfactory_assertion_probe")
  check.holds("each assertion of Minitest is a method of Minitest::Assertions, and each of Active Support one of its own") do
    minitest.keys.all? { test.method(_1).owner == Minitest::Assertions } &&
      rails.keys.all? { [ActiveSupport::Testing::Assertions, ActiveSupport::TestCase].include?(test.method(_1).owner) }
  end
  returned = typed.to_h do |name|
    value = check.observing { test.public_send(name, *PASSING.fetch(name).call) }
    [name, value.equal?(true) ? "true" : value.inspect]
  end

  check.holds("a failing assertion raises Minitest::Assertion and gives nothing back") do
    check.observing { test.assert(false) }
    false
  rescue Minitest::Assertion
    true
  end
  check.holds("ActiveSupport::TestCase is a Minitest::Test") { ActiveSupport::TestCase.superclass == Minitest::Test }
  check.holds("ActiveSupport::TestCase extends ActiveSupport::Testing::Declarative") do
    ActiveSupport::TestCase.singleton_class.include?(ActiveSupport::Testing::Declarative)
  end
  check.holds("ActiveSupport::TestCase includes ActiveSupport::Testing::Assertions") do
    ActiveSupport::TestCase.include?(ActiveSupport::Testing::Assertions)
  end
  check.holds("Minitest::Test includes Minitest::Assertions") { Minitest::Test.include?(Minitest::Assertions) }
  check.holds("ActionDispatch::IntegrationTest is an ActiveSupport::TestCase") do
    ActionDispatch::IntegrationTest.superclass == ActiveSupport::TestCase
  end
  probe = Class.new(ActiveSupport::TestCase) { def self.name = "SigfactoryAssertionProbeTest" }
  check.holds("a test block is a method of the test") do
    check.observing { probe.test("runs") { nil } }
    probe.public_method_defined?(:test_runs, false)
  end
  check.holds("a setup block is a before callback of the test") do
    check.observing { probe.setup { nil } }
    probe.__callbacks[:setup].map(&:kind) == [:before]
  end
  check.saw(returned:)
end

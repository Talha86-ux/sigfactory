# frozen_string_literal: true

# The contract of Turbo's test helper: where turbo-rails is locked, its
# engine makes every ActiveSupport::TestCase include
# Turbo::Broadcastable::TestHelper, which includes ActionCable::TestHelper,
# so every test case has the broadcast assertions. README.md beside this
# file says what it stands on.
#
# Boundary: this file reads the locked source and what the conformance
# saw, and writes signatures. It loads no gem of the application;
# turbo_test_helper_conformance.rb does, in a child Ruby.

require "prism"
require_relative "../../../contract"
require "readers/class_body"
require_relative "../../actioncable/cable_assertions/cable_assertions"

module Contracts
  class TurboTestHelper < Contract
    about "Turbo's engine makes ActiveSupport::TestCase include the broadcast assertions of ActionCable::TestHelper."
    # It adds a mixin of the module that the cable assertions write.
    after "cable_assertions"

    # The conformance runs the assertions of the locked Action Cable and
    # Minitest through Turbo's helper, so those are installed too. They come
    # first: the child takes the gems in this order, and Turbo would take
    # other ones than the locked ones before them.
    stands_on "minitest", "lib/minitest/assertions.rb" => ["def assert_equal exp, act, msg = nil"]
    stands_on "actioncable", "lib/action_cable/test_helper.rb" => ["def assert_broadcasts(stream, number, &block)"]
    # The three reads below are of class bodies and blocks, which no
    # method holds. A line of text there says that the line is somewhere
    # in the file; the tree says where it runs and under which conditions.
    stands_on "activesupport", { "lib/active_support/test_case.rb" => [] } do |source|
      {} if runs_hooks?(source)
    end
    stands_on "turbo-rails", { "lib/turbo/engine.rb" => [] } do |source|
      { runs: RUNS } if inclusion(source) == RUNS
    end
    stands_on "turbo-rails", { "lib/turbo/broadcastable/test_helper.rb" => [] } do |source|
      {} if mixed_in(source)&.include?("ActionCable::TestHelper")
    end
    # The helper includes this module too, so the conformance loads its
    # file. The contract takes nothing from it.
    stands_on "turbo-rails", { "app/channels/turbo/streams/stream_name.rb" => [] }
    derives "that ActiveSupport::TestCase runs the load hooks named active_support_test_case on itself, read from the locked class body",
      "that Turbo's engine includes Turbo::Broadcastable::TestHelper in one place: in an initializer, in the load hook of Action Cable, in the load hook of the test case, where Active Job is defined, and on no other condition, read from the locked engine",
      "that Turbo::Broadcastable::TestHelper is a concern that includes ActionCable::TestHelper in the class that includes it, read from the locked module"
    at_run_time "defined?(ActiveJob)",
      assumed: "the engine runs the include only where Active Job is loaded, which a Rails test suite does; the conformance boots no application to see the engine run it"
    at_run_time "ActiveSupport.on_load(:action_cable)",
      assumed: "the engine runs the include only once Action Cable's server class is loaded, which an application that mounts the cable does when it draws its routes; the conformance boots no application to see it"
    # It runs the cases of the cable assertions on a test case that
    # includes Turbo's helper, in a child Ruby on the locked archives.
    observed_by "turbo_test_helper_conformance", on: :archives
    # Its certificate decides the cases with the cable assertions' model.
    certifies_with "cable_assertions"
    assumes "the test suite loads Active Job, as Rails does, so the engine runs the include",
      "the test process loads Action Cable's server class before a test runs, as drawing the routes of an application that mounts the cable does"

    HELPER = "Turbo::Broadcastable::TestHelper"
    # Where the engine must hold its one include of the helper, outermost
    # first. An engine that adds a condition, or drops one, gives another
    # list, and the contract then writes nothing: the two `at_run_time`
    # values above are the conditions of this list and of no other.
    RUNS = ["initializer", "on_load(:action_cable)", "on_load(:active_support_test_case)", "if defined?(ActiveJob)"].freeze

    def self.write(page)
      page.stop("the cable assertions were not written") unless page.wrote("cable_assertions")
      page.observed(cases: CableAssertions::CASES)
      page.add(<<~RBS)
        class ::ActiveSupport::TestCase
          include ::ActionCable::TestHelper
        end
      RBS
    end

    # Lean decides that every case of the cable assertions ran through
    # Turbo's helper, and each case with the cable assertions' checker.
    def self.certify(lean, report, _signatures)
      cases = report.fetch("observations").fetch("cases")
      lean.decide "agrees", lean.list(CableAssertions::CASES.keys.map { lean.string(_1) }), lean.list(cases.keys.map { lean.string(_1) }),
        about: "Every case of the cable assertions ran through Turbo's helper."
      cases.each do |name, row|
        lean.decide lean.of("cable_assertions", "checkRow"), CableAssertions.row(lean, row),
          about: "What the case #{name} counted through Turbo's helper and what its assertion gave."
      end
    end

    def self.examples(probe, _report)
      probe.inherits "::ActiveSupport::TestCase"
      probe.accepts 'assert_broadcasts("probe", 2)', as: "true"
      probe.accepts 'assert_no_broadcasts("probe") { :ignored }', as: "true"
      probe.accepts 'assert_broadcast_on("probe", { message: "ok" })', as: "true"
      probe.refuses 'assert_broadcasts("probe", "two")', because: "Ruby::ArgumentTypeMismatch"
      probe.refuses 'assert_no_broadcasts("probe")', as: "::Integer"
    end

    class << self
      # Whether the class body of ActiveSupport::TestCase hands itself to
      # the load hooks that the engine's block waits for.
      def runs_hooks?(source)
        (body(source, "ActiveSupport::TestCase")&.body || []).any? do |node|
          node.is_a?(Prism::CallNode) && node.name == :run_load_hooks && node.receiver&.slice == "ActiveSupport" &&
            (arguments = node.arguments&.arguments) && arguments.size == 2 &&
            arguments.first.is_a?(Prism::SymbolNode) && arguments.first.unescaped == "active_support_test_case" &&
            arguments.last.is_a?(Prism::SelfNode)
        end
      end

      # What stands around the engine's one include of the helper,
      # outermost first: the initializer, each load hook, each `if` on a
      # `defined?`. Nil when the engine includes it in no place or in
      # several, when anything else stands around it (an `unless`, an
      # `else` branch, a method, another call with a block), or when a
      # statement before it may leave its block early.
      def inclusion(source)
        engine = body(source, "Turbo::Engine") or return
        chains = []
        walk = lambda do |node, above|
          chains << [above, node] if includes?(node, HELPER)
          node.compact_child_nodes.each { walk.(_1, above + [node]) }
        end
        walk.(engine, [])
        return unless chains.one?
        (_, *above), inclusion = chains.first
        runs = []
        within = engine
        until above.empty?
          node = above.shift
          case node
          when Prism::CallNode
            block, inner = above.shift(2)
            return unless block.is_a?(Prism::BlockNode) && block.equal?(node.block) && inner.is_a?(Prism::StatementsNode)
            step = runs.empty? ? (node.name == :initializer && !node.receiver && "initializer") : hook(node)
            return unless step
            runs << step
          when Prism::IfNode
            inner = above.shift
            return unless inner.is_a?(Prism::StatementsNode) && inner.equal?(node.statements) && node.predicate.is_a?(Prism::DefinedNode)
            runs << "if #{node.predicate.slice}"
          else
            return
          end
          return if leaves_early?(within, node)
          within = inner
        end
        return if leaves_early?(within, inclusion)
        runs
      end

      # The modules that the helper includes in the class that includes
      # it: the includes of the `included` block of a concern.
      def mixed_in(source)
        helper = body(source, HELPER) or return
        return unless ClassBody.says?(source, HELPER, :extend, "ActiveSupport::Concern")
        blocks = helper.body.select { _1.is_a?(Prism::CallNode) && _1.name == :included && !_1.receiver && !_1.arguments && _1.block.is_a?(Prism::BlockNode) }
        return unless blocks.one? && blocks.first.block.body.is_a?(Prism::StatementsNode)
        blocks.first.block.body.body.select { includes?(_1) }.flat_map { |node| node.arguments.arguments.map { _1.slice.delete_prefix("::") } }
      end

      private

      # The statements of the class or module with this whole name.
      def body(source, name)
        found = ClassBody.find(source, name)&.body
        found if found.is_a?(Prism::StatementsNode)
      end

      def includes?(node, name = nil)
        node.is_a?(Prism::CallNode) && node.name == :include && !node.receiver && !node.block && node.arguments &&
          (name.nil? || node.arguments.arguments.any? { _1.slice.delete_prefix("::") == name })
      end

      # The name of the load hook whose block the call registers. A call
      # with more arguments may yield in place of evaluating on the class.
      def hook(call)
        arguments = call.arguments&.arguments
        return unless call.name == :on_load && call.receiver&.slice&.delete_prefix("::") == "ActiveSupport" &&
                      arguments&.one? && arguments.first.is_a?(Prism::SymbolNode)
        "on_load(:#{arguments.first.unescaped})"
      end

      # Whether a statement of the block before this one can end the
      # block before this one runs.
      def leaves_early?(statements, upto)
        statements.body.take_while { !_1.equal?(upto) }.any? { jumps?(_1, false) }
      end

      # A `next` or a `break` in a block of its own ends that block
      # alone. A `return` there can still end the block around it.
      def jumps?(node, nested)
        case node
        when Prism::ReturnNode then true
        when Prism::NextNode, Prism::BreakNode then !nested
        when Prism::DefNode, Prism::LambdaNode, Prism::ClassNode, Prism::ModuleNode then false
        else node.compact_child_nodes.any? { jumps?(_1, nested || node.is_a?(Prism::BlockNode) || node.is_a?(Prism::WhileNode) || node.is_a?(Prism::UntilNode) || node.is_a?(Prism::ForNode)) }
        end
      end
    end
  end
end

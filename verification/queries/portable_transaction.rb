# frozen_string_literal: true

# Validate class and instance transaction contracts against locked Rails.
require_relative "../web/portable_parameters"
require "prism"

module PortableTransaction
  OBSERVED_BY = %w[transaction_conformance].freeze
  RUN_TIME_VALUES = {
    "ActiveRecord.default_transaction_isolation_level" =>
      "free: the level changes when a transaction raises, not what it returns; the contract types the block's value"
  }.freeze
  FORWARD = "lib/active_record/transactions.rb"
  ADAPTER = "lib/active_record/connection_adapters/abstract/database_statements.rb"
  MANAGER = "lib/active_record/connection_adapters/abstract/transaction.rb"
  HANDLE = "lib/active_record/transaction.rb"
  # The values closed? can return are read from the locked bodies
  # (closed_states), not from a reviewed digest of each file, so a version
  # that moves other code in these files keeps the contract.
  DERIVED_PREMISES = ["the values ActiveRecord::Transaction#closed? returns, read from the locked TransactionState"].freeze
  SOURCES = { "activerecord" => {
    FORWARD => ["def transaction(**options, &block)", "connection.transaction(**options, &block)",
      "self.class.transaction(**options, &block)"],
    ADAPTER => ["def transaction(requires_new: nil, isolation: nil, joinable: true, &block)",
      "if !requires_new && current_transaction.joinable?", "yield current_transaction.user_transaction",
      "within_new_transaction(isolation: isolation, joinable: joinable, &block)", "rescue ActiveRecord::Rollback"],
    MANAGER => ["yield transaction.user_transaction", "rollback_transaction", "commit_transaction"],
    HANDLE => ["def open?", "!closed?", "def closed?", "@internal_transaction.nil? || @internal_transaction.closed?"]
  } }.freeze
  CASES = {
    "committed" => ["value", true], "false_value" => ["falseValue", true],
    "rolled_back" => ["nilValue", false], "raised" => ["exception", false],
    "joined_rollback" => ["nilValue", true], "savepoint_rollback" => ["nilValue", false]
  }.freeze
  HANDLES = { "before" => [true, nil], "after" => [false, "fully_committed"],
    "nonjoinable" => [false, true], "rolled_back" => [false, "fully_rolledback"],
    "savepoint" => [false, "rolledback"] }.freeze
  CLOSED_RESULTS = {
    "nil" => "nilValue", "true" => "trueValue", ":committed" => "committed", ":fully_committed" => "fullyCommitted",
    ":rolledback" => "rolledBack", ":fully_rolledback" => "fullyRolledBack", ":invalidated" => "invalidated"
  }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: SOURCES)
    return { unresolved: "missing matching transaction sources" } unless sources
    states = closed_states(lock, cache)
    return { unresolved: "closed? returns a value the transaction model does not name" } unless states
    { lock: Digest::SHA256.hexdigest(lock), sources:, closed_states: states }
  end

  # What ActiveRecord::Transaction#closed? can return, from the locked
  # bodies: true when there is no internal transaction, else the internal
  # transaction's closed?, which is its TransactionState's finalized?, which
  # is the state itself. The state is each value TransactionState writes to
  # @state: a Symbol, nil, or the argument of initialize, whose default is
  # nil while every TransactionState.new in the file passes none. Nil when a
  # body has another shape, or a value is one the Lean model does not name.
  def self.closed_states(lock, cache)
    gem = Inventory.packages(lock, cache).find { _1[:name] == "activerecord" }
    return unless gem && gem[:sha256]
    trees = {}
    Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |path, entry|
      trees[path] = Prism.parse(entry.read).value if [MANAGER, HANDLE].include?(path)
    end
    return unless trees.size == 2
    find = ->(tree, klass, name) do
      owner = tree.breadth_first_search { _1.is_a?(Prism::ClassNode) && _1.constant_path.slice == klass }
      owner&.body&.body&.find { _1.is_a?(Prism::DefNode) && _1.name == name && !_1.receiver }
    end
    statement = ->(method) { method&.body&.body&.one? && method.body.body.first }
    handle = statement.(find.(trees.fetch(HANDLE), "Transaction", :closed?))
    return unless handle&.slice == "@internal_transaction.nil? || @internal_transaction.closed?"
    internal = statement.(find.(trees.fetch(MANAGER), "Transaction", :closed?))
    return unless internal&.slice == "@state.finalized?"
    finalized = statement.(find.(trees.fetch(MANAGER), "TransactionState", :finalized?))
    return unless finalized.is_a?(Prism::InstanceVariableReadNode) && finalized.name == :@state
    state = trees.fetch(MANAGER).breadth_first_search { _1.is_a?(Prism::ClassNode) && _1.constant_path.slice == "TransactionState" }
    initialize = find.(trees.fetch(MANAGER), "TransactionState", :initialize)
    default = initialize&.parameters&.optionals&.find { _1.name == :state }
    constructions = []
    trees.fetch(MANAGER).breadth_first_search do |node|
      constructions << node if node.is_a?(Prism::CallNode) && node.name == :new && node.receiver&.slice == "TransactionState"
      false
    end
    writes = []
    state.breadth_first_search { writes << _1 if _1.is_a?(Prism::InstanceVariableWriteNode) && _1.name == :@state; false }
    values = writes.map do |write|
      case write.value
      when Prism::SymbolNode then ":#{write.value.unescaped}"
      when Prism::NilNode then "nil"
      when Prism::LocalVariableReadNode
        next "nil" if write.value.name == :state && default&.value.is_a?(Prism::NilNode) && constructions.all? { _1.arguments.nil? }
      end
    end
    return if values.include?(nil)
    states = (["true"] + values).uniq
    states if (states - CLOSED_RESULTS.keys).empty?
  end

  def self.render(signature, path, lock, cache)
    return [signature, { unresolved: "no transaction conformance" }] unless File.file?(path)
    conformance = JSON.parse(File.binread(path))
    return [signature, conformance.transform_keys(&:to_sym)] if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different transaction sources" unless conformance.slice("lock", "sources", "closed_states") == expected
    raise "Different transaction conformance" unless conformance.fetch("cases") == CASES &&
      conformance.fetch("handles") == HANDLES
    rbs = <<~RBS
      class ::ActiveRecord::Transaction
        def open?: () -> bool
        def closed?: () -> (#{(CLOSED_RESULTS.keys & conformance.fetch("closed_states")).join(" | ")})
      end
      class ::ActiveRecord::Base
        def self.transaction: [A] (?requires_new: bool?, ?joinable: bool) { (::ActiveRecord::Transaction) -> A } -> A?
        def transaction: [A] (?requires_new: bool?, ?joinable: bool) { (::ActiveRecord::Transaction) -> A } -> A?
      end
    RBS
    [signature + rbs, { observations: conformance, probes: probe(rbs),
      certificate: certificate(rbs, conformance) }]
  end

  def self.probe(rbs)
    ruby = <<~RUBY
      class TransactionProbe < ActiveRecord::Base
        def class_result = TransactionProbe.transaction { "done" }
        def instance_result = transaction(requires_new: true) { |handle| handle.open? }
        def wrong_result = transaction { "done" }
        def missing_block = transaction
        def wrong_flag = transaction(joinable: "no") { 1 }
        def wrong_closed(handle) = handle.closed?
      end
    RUBY
    methods = <<~RBS
      module ::ActiveRecord
      end
      class TransactionProbe < ::ActiveRecord::Base
        def class_result: () -> ::String?
        def instance_result: () -> (bool | nil)
        def wrong_result: () -> ::String
        def missing_block: () -> void
        def wrong_flag: () -> void
        def wrong_closed: (::ActiveRecord::Transaction) -> bool
      end
    RBS
    diagnostics = Portable.measure({ "app/transaction_probe.rb" => ruby }, methods + rbs).fetch(:diagnostics)
    expected = [[4, "Ruby::MethodBodyTypeMismatch"], [5, "Ruby::RequiredBlockMissing"],
      [6, "Ruby::ArgumentTypeMismatch"], [7, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected transaction diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: expected.size }
  end

  def self.certificate(rbs, conformance)
    handle, base = RBS::Parser.parse_signature(rbs).last
    members = base.members
    nullable = members.map do |method|
      type = method.overloads.first.method_type
      type.block.required && type.block.type.return_type.to_s == "A" && type.type.return_type.to_s == "A?"
    end
    rows = CASES.keys.map do |name|
      result, persists = conformance.fetch("cases").fetch(name)
      "(.#{name.gsub(/_([a-z])/) { Regexp.last_match(1).upcase }}, .#{result}, #{persists})"
    end.join(", ")
    closed_type = handle.members.find { _1.name == :closed? }.overloads.first.method_type.type.return_type
    states = closed_type.types.map { |type| ".#{CLOSED_RESULTS.fetch(type.to_s)}" }.join(", ")
    observations = conformance.fetch("handles").values.map do |opened, closed|
      scalar = closed.is_a?(String) ? ":#{closed}" : closed.inspect
      "(.#{CLOSED_RESULTS.fetch(scalar)}, #{opened})"
    end.join(", ")
    <<~LEAN
      import Transaction
      open Sigfactory.Transaction
      example : [#{rows}].all checkCase = true := by decide
      example : [#{nullable.join(', ')}].all id = true := by decide
      example : checkHandles [#{states}] [#{observations}] = true := by decide
    LEAN
  end
end

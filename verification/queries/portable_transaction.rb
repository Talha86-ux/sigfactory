# frozen_string_literal: true

# Validate class and instance transaction contracts against locked Rails.
require_relative "../web/portable_parameters"

module PortableTransaction
  FORWARD = "lib/active_record/transactions.rb"
  ADAPTER = "lib/active_record/connection_adapters/abstract/database_statements.rb"
  MANAGER = "lib/active_record/connection_adapters/abstract/transaction.rb"
  HANDLE = "lib/active_record/transaction.rb"
  # The reviewed files, whole: the states closed? can return live in them.
  # Rails 8.2 changes savepoints, instrumentation, and deprecations there,
  # and keeps the same states.
  STATE_SOURCES = {
    MANAGER => ["c52289e60b202ac00aa58ca84849191b0cd0c608ae12891d45ab53a1543313fe",
      "6db35a521f503b95fc94e739142e4148badd9fa6e7b853e3f6ed64a97fdd3be7"],
    HANDLE => ["40d00b2caca82813708789d6d793b6d070f758b679d767edba57bb72efdaaf27",
      "45d380b956ed3651586973dafb00ade46bb68c0f44f0f91214d0ca6e6ffaaae7"]
  }.freeze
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
    unless sources && STATE_SOURCES.all? { |file, digests| digests.include?(sources.fetch(file).fetch(:sha256)) }
      return { unresolved: "missing matching transaction and state sources" }
    end
    { lock: Digest::SHA256.hexdigest(lock), sources: }
  end

  def self.render(signature, path, lock, cache)
    return [signature, { unresolved: "no transaction replay" }] unless File.file?(path)
    replay = JSON.parse(File.binread(path))
    return [signature, replay.transform_keys(&:to_sym)] if replay["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different transaction sources" unless replay.slice("lock", "sources") == expected
    raise "Different transaction replay" unless replay.fetch("cases") == CASES &&
      replay.fetch("handles") == HANDLES
    rbs = <<~RBS
      class ::ActiveRecord::Transaction
        def open?: () -> bool
        def closed?: () -> (#{CLOSED_RESULTS.keys.join(' | ')})
      end
      class ::ActiveRecord::Base
        def self.transaction: [A] (?requires_new: bool?, ?joinable: bool) { (::ActiveRecord::Transaction) -> A } -> A?
        def transaction: [A] (?requires_new: bool?, ?joinable: bool) { (::ActiveRecord::Transaction) -> A } -> A?
      end
    RBS
    [signature + rbs, { observations: replay, probes: probe(rbs),
      certificate: certificate(rbs, replay) }]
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

  def self.certificate(rbs, replay)
    handle, base = RBS::Parser.parse_signature(rbs).last
    members = base.members
    nullable = members.map do |method|
      type = method.overloads.first.method_type
      type.block.required && type.block.type.return_type.to_s == "A" && type.type.return_type.to_s == "A?"
    end
    rows = CASES.keys.map do |name|
      result, persists = replay.fetch("cases").fetch(name)
      "(.#{name.gsub(/_([a-z])/) { Regexp.last_match(1).upcase }}, .#{result}, #{persists})"
    end.join(", ")
    closed_type = handle.members.find { _1.name == :closed? }.overloads.first.method_type.type.return_type
    states = closed_type.types.map { |type| ".#{CLOSED_RESULTS.fetch(type.to_s)}" }.join(", ")
    observations = replay.fetch("handles").values.map do |opened, closed|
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

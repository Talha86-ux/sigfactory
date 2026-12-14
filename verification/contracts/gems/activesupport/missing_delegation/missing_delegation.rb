# frozen_string_literal: true

# The contract of delegate_missing_to on a model: for a model that says
# `delegate_missing_to :reader`, with the reader a belongs_to or has_one
# association, the model has the singleton declaration and one reader for
# each column reader of the target that the model does not answer itself.
# README.md beside this file says what it stands on.
#
# Boundary: this file reads the application's model files, the schema
# rows, and the model rows that the model query stage wrote, and writes
# signatures. It loads no gem of the application;
# missing_delegation_conformance.rb does.

require "digest"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"

module Contracts
  class MissingDelegation < Contract
    about "A model that says delegate_missing_to with an association reader answers each public column reader of the target that it does not define itself, with the target's type, made optional by allow_nil: true."
    # The two stages after the model queries come first: the named scopes
    # and the concerns.
    after "concerns"

    stands_on "activesupport",
      "lib/active_support/core_ext/module/delegation.rb" => ["def delegate_missing_to(target, allow_nil: nil)"],
      "lib/active_support/delegation.rb" => ["def generate_method_missing(owner, target, allow_nil: nil)",
        "if __target.nil? && !nil.respond_to?(method)", "elsif __target.respond_to?(method)",
        "__target.public_send(method, ...)", "nil_behavior = if allow_nil",
        "return false if name == :marshal_dump || name == :_dump"]
    # The Lean model takes whether the target is there and whether nil is
    # allowed.
    at_run_time "the target that the reader gives", :argument
    at_run_time "the public methods of the target",
      guarded: "the contract forwards only the column readers of a target whose class body changes no visibility, and leaves out what Active Record's base class, the application's base class, and nil answer"
    # It forwards through a strict and an optional forwarder, and lists
    # the methods that the base classes and nil answer.
    observed_by "missing_delegation_conformance"
    # Each row of the report repeats them, as the old stage wrote it.
    ASSUMPTIONS = ["Ordinary public association readers and delegation", "No later method overrides or extra loading"].freeze
    assumes(*ASSUMPTIONS)

    def self.declaration(call)
      return unless call.name == :delegate_missing_to && !call.receiver && !call.block
      args = call.arguments&.arguments
      return unless args && (1..2).cover?(args.size) && args.first.is_a?(Prism::SymbolNode)
      reader = PortableSchema.literal(args.first) or return
      return { reader:, allow_nil: false } if args.one?
      keywords = args.last
      return unless keywords.is_a?(Prism::KeywordHashNode) && keywords.elements.one?
      option = keywords.elements.first
      return unless option.is_a?(Prism::AssocNode) && option.key.slice == "allow_nil:"
      return unless option.value.is_a?(Prism::TrueNode) || option.value.is_a?(Prism::FalseNode)
      { reader:, allow_nil: option.value.is_a?(Prism::TrueNode), explicit_nil_policy: true }
    end

    # The names the model answers itself, or nil when its class body holds
    # something that could answer more (a method_missing of its own, or a
    # call the contract does not read).
    def self.owner_contract(model, statements)
      return unless statements.all? do |node|
        node.is_a?(Prism::DefNode) ||
          (node.is_a?(Prism::CallNode) && !node.receiver && %i[attribute belongs_to delegate_missing_to].include?(node.name))
      end
      methods = statements.grep(Prism::DefNode).reject(&:receiver).map { _1.name.to_s }
      return unless (methods & %w[method_missing respond_to_missing?]).empty?
      methods + (model.fetch(:columns) + model.fetch(:associations)).filter_map { _1[:name] }
    end

    def self.forwarded_types(model, target, groups, reserved, allow_nil)
      owner = groups.fetch(model.fetch(:owner)).first.last
      shadowed = owner_contract(model, owner.body&.body || [])
      return {} unless shadowed
      target_node = groups.fetch(target.fetch(:name)).first.last
      visible = (target_node.body&.body || []).grep(Prism::CallNode).none? do |call|
        %i[private protected private_class_method undef_method remove_method].include?(call.name)
      end
      return {} unless visible
      target.fetch(:pluck_types).except(*shadowed, *reserved, "marshal_dump", "_dump").transform_values do |type|
        allow_nil && !RBS::Parser.parse_type(type).is_a?(RBS::Types::Optional) ? "(#{type})?" : type
      end
    end

    # The model facts come from the model query stage, which runs before.
    def self.write(page)
      models = page.report.dig(:model_queries, :models) or page.stop("the model queries wrote no models")
      reserved = page.observed.fetch("reserved")
      files = page.files
      groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
      by_name = models.to_h { [_1.fetch(:name), _1] }
      rows = page.report.fetch(:models).filter_map do |model|
        owner = model.fetch(:owner)
        path, klass = groups.fetch(owner).first
        calls = (klass.body&.body || []).grep(Prism::CallNode).select { _1.name == :delegate_missing_to }
        next unless calls.one?
        call = calls.first
        contract = declaration(call) or next
        edge = model.fetch(:associations).find { _1[:name] == contract[:reader] && _1[:type] }
        next unless edge && %i[belongs_to has_one].include?(edge[:kind])
        target = by_name[edge[:target]]
        readers = target ? forwarded_types(model, target, groups, reserved, contract.fetch(:allow_nil)) : {}
        reason = "open polymorphic target" if edge[:polymorphic]
        reason ||= "method lookup not established" if readers.empty?
        contract.merge(owner:, target: edge[:target], path:, line: call.location.start_line,
          sha256: Digest::SHA256.hexdigest(files.fetch(path)), readers:, reason:, assumptions: ASSUMPTIONS)
      end
      # The certificate reads the rows, an empty list too.
      page.note(rows:)
      rows.each do |row|
        argument = ":#{row.fetch(:reader)}"
        argument += ", allow_nil: #{row.fetch(:allow_nil)}" if row[:explicit_nil_policy]
        readers = row.fetch(:readers).map { |name, type| "  def #{name}: () -> #{type}\n" }.join
        page.add "class ::#{row.fetch(:owner)}\n  def self.delegate_missing_to: (#{argument}) -> void\n#{readers}end\n"
      end
    end

    # A forwarded reader gives the target's type, and a call that says it
    # gives another type is refused.
    def self.examples(probe, report)
      row = report.fetch("rows").find { _1.fetch("readers").any? } or return
      readers = row.fetch("readers")
      reader = readers.key?("status") ? "status" : readers.keys.first
      record = "::#{row.fetch('owner')}"
      probe.accepts "record.#{reader}", record:, as: readers.fetch(reader)
      probe.refuses "record.#{reader}", record:, as: "::Array[::String]"
    end

    # Each row's declaration is the one written, each forwarded reader has
    # the target's type with the nil policy, and Lean proves the dispatch
    # for the policy. The conformance stopped the run where the dispatch
    # differs from the model.
    def self.certify(lean, report, signatures)
      rows = report.fetch("rows")
      return if rows.empty?
      rows.each do |row|
        owner = "::#{row.fetch('owner')}"
        reader = row.fetch("reader")
        policy = row.fetch("allow_nil")
        options = row["explicit_nil_policy"] ? ", allow_nil: #{policy}" : ""
        declared = signatures.overloads(owner, "delegate_missing_to", kind: :singleton)
        raise "#{owner}.delegate_missing_to is written as #{declared.inspect}" unless declared == ["(:#{reader}#{options}) -> void"]
        projected = row.fetch("readers")
        next if projected.empty?
        target = "::#{row.fetch('target')}"
        projected.each do |method, type|
          expected = signatures.overloads(target, method, kind: :instance)
          raise "#{target}##{method} is written as #{expected.inspect}" unless expected.one? && expected.first.start_with?("() -> ")
          target_type = RBS::Parser.parse_method_type(expected.first).type.return_type
          allowed = policy && !target_type.is_a?(RBS::Types::Optional) ? RBS::Parser.parse_method_type("() -> (#{target_type})?").to_s : expected.first
          actual = signatures.overloads(owner, method, kind: :instance)
          raise "#{owner}##{method} is written as #{actual.inspect}, not #{allowed}" unless actual == [allowed] && RBS::Parser.parse_method_type("() -> #{type}").to_s == allowed
        end
        lean.state "delegateMissing false true true #{policy} = .forwarded", by: "delegation_forwards_public _",
          about: "#{row.fetch('owner')} forwards to #{row.fetch('target')}"
        lean.state "delegateMissing false false false #{policy} = #{policy ? '.absentNil' : '.absentError'}",
          by: "delegation_preserves_nil_policy _", about: "#{row.fetch('owner')} with no #{reader}"
      end
    end
  end
end

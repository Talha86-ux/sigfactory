# frozen_string_literal: true

# Bind self inside the block registered by a model. Keep the inherited
# call shape because the same class can also register a method by name.

require_relative "../../../contract"

module Contracts
  class RecordCallbacks < Contract
    about "A record runs its own after_create and after_destroy blocks."
    after "model_members"
    stands_on "activerecord", "lib/active_record/callbacks.rb" => []
    stands_on "activemodel", "lib/active_model/callbacks.rb" => []
    stands_on "activesupport", "lib/active_support/callbacks.rb" => []
    derives "the receiver of each block from the identity of a fresh record on save and destroy"
    observed_by "record_callbacks_conformance"
    at_run_time "the callback chain", free: "a skipped callback gives no other receiver to its block"
    assumes "the model keeps the Active Record registration methods and the Active Support callback runner"

    HOOKS = %i[after_create after_destroy].freeze
    TYPE = "(*untyped) ?{ (*untyped, **untyped) [self: instance] -> untyped } -> untyped"

    def self.hooks(body)
      HOOKS.select do |hook|
        calls = body.select { _1.is_a?(Prism::CallNode) && _1.name == hook }
        calls.any? && calls.all? do |call|
          !call.receiver && !call.arguments && call.block.is_a?(Prism::BlockNode) && !call.block.parameters
        end && body.none? { _1.is_a?(Prism::DefNode) && _1.receiver && _1.name == hook }
      end
    end

    def self.write(page)
      groups = PortableSchema.model_nodes(page.files, true)
      blocks = []
      page.report.fetch(:models).each do |model|
        owner = model.fetch(:owner)
        next unless groups[owner].one?
        _, node = groups[owner].first
        next unless node.body.is_a?(Prism::StatementsNode)
        hooks(node.body.body).each do |hook|
          next unless page.written.methods(owner, hook, kind: :singleton).empty?
          blocks << [owner, hook.to_s]
        end
      end
      return if blocks.empty?
      page.observed(after_create: true, after_destroy: true)
      blocks.each { |owner, hook| page.add("class ::#{owner}\n  def self.#{hook}: #{TYPE}\nend\n") }
      page.note(blocks:)
    end

    def self.examples(probe, report)
      report.fetch("blocks").each do |owner, hook|
        probe.accepts "#{owner}.#{hook} { self }", as: "untyped"
        probe.refuses "#{owner}.#{hook} { missing_parcel_label }", as: "untyped", because: "Ruby::NoMethod"
      end
    end

    def self.certify(lean, report, signatures)
      report.fetch("blocks").each do |owner, hook|
        types = signatures.overloads(owner, hook.to_sym, kind: :singleton)
        lean.decide "onRecord", report.fetch("observations").fetch(hook), lean.words(types), about: "#{owner}.#{hook}"
      end
    end
  end
end

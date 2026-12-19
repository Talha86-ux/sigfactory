# frozen_string_literal: true

# Model.new takes one hash of the fields that create! takes. The sheet
# carries the same guard to the column writers that rely on assignment.
require_relative "../../../contract"

module Contracts
  class Construction < Contract
    about "Model.new takes one create_attributes hash and yields the new record when the model keeps its constructor and its writers are known."
    after "model_members"

    stands_on "activerecord",
      "lib/active_record/inheritance.rb" => ["def new(attributes = nil, &block)", "subclass.new(attributes, &block)"],
      "lib/active_record/core.rb" => ["def initialize(attributes = nil)", "yield self if block_given?", "_run_initialize_callbacks"]
    stands_on "activemodel",
      "lib/active_model/api.rb" => ["def initialize(attributes = {})", "assign_attributes(attributes) if attributes"],
      "lib/active_model/attribute_assignment.rb" => ["def assign_attributes(new_attributes)", "unless new_attributes.respond_to?(:each_pair)",
        'setter = :"#{k}="', "public_send(setter, v)"],
      "lib/active_model/forbidden_attributes_protection.rb" => ["if attributes.respond_to?(:permitted?)",
        "raise ActiveModel::ForbiddenAttributesError if !attributes.permitted?"]
    at_run_time "model.new and initialize", guarded: "the model body replaces neither method and its writers are known"
    observed_by "construction_conformance"
    assumes "Ordinary model construction without later overrides or custom dispatch"

    OBSERVATIONS = %w[record block subclass unknown_rejected unpermitted_rejected permitted writer].to_h { [_1, true] }.freeze

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      page.observed(**OBSERVATIONS)
      parameters = !!page.report.dig(:contracts, :strong_parameters, :sources)
      rows = sheets.filter_map do |sheet|
        allowed = !sheet.overridden.include?(:new) && !sheet.instance_defs.include?("initialize") &&
          sheet.facts.fetch(:writers_complete)
        sheet.found(class_construct: allowed, construct_parameters: allowed && parameters)
        next unless allowed

        target = sheet.target
        block = "?{ (#{target}) -> void }"
        sheet.member(:construction, "  def initialize: (?#{target}::create_attributes) #{block} -> void\n", on: %i[model])
        sheet.member(:construction, "                | (::ActionController::Parameters) #{block} -> void\n", on: %i[model]) if parameters
        { name: sheet.name, parameters:, id: sheet.write["id"] }
      end
      page.note(models: rows)
    end

    def self.examples(probe, report)
      row = report.fetch("models").find { _1["id"] == "::Integer?" } or return
      owner = "::#{row.fetch('name')}"
      probe.accepts "#{owner}.new(id: 1) { |record| record }", as: owner
      probe.accepts "#{owner}.new", as: owner
      # With the Parameters overload beside it no overload takes the
      # value; without it the one overload refuses the argument.
      refused = row.fetch("parameters") ? "Ruby::UnresolvedOverloading" : "Ruby::ArgumentTypeMismatch"
      probe.refuses "#{owner}.new(unknown_sigfactory_field: 1)", as: owner, because: refused
      probe.refuses "#{owner}.new([{ id: 1 }])", as: owner, because: refused
      probe.refuses "#{owner}.new(id: 1)", as: "::String"
    end

    def self.certify(lean, report, signatures)
      raise "Changed construction conformance" unless report.fetch("observations") == OBSERVATIONS
      lean.state "∀ (write : Nat → String → String → Nat) (r : Nat) (k v : String), assign write r [(k, v)] = write r k v",
        by: "fun write r k v => assign_one write r k v"
      lean.state "∀ (model : String) (size : Nat), build model (.many size) = none", by: "build_refuses_batches"
      report.fetch("models").each do |row|
        name = row.fetch("name")
        declarations = signatures.methods(name, "initialize", kind: :instance)
        raise "Changed new contract for #{name}" unless declarations.one?
        methods = declarations.first.overloads.map { _1.method_type.to_s }
        block = "?{ (::#{name}) -> void }"
        expected = ["(?::#{name}::create_attributes) #{block} -> void"]
        expected << "(::ActionController::Parameters) #{block} -> void" if row.fetch("parameters")
        raise "Changed new contract for #{name}" unless methods == expected
        lean.state "build #{lean.word(name)} .one = some (.record #{lean.word(name)})", by: "rfl"
      end
    end
  end
end

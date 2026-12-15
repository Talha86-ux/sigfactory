# frozen_string_literal: true

require "digest"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"
require_relative "../../../../models/portable_custom_attributes"

# The contract of a money column: a model that says
# `attribute :amount, Money::Type.new` on an integer column reads that
# column as the application's Money, and takes a Money or a number of
# cents. The model queries read the codec that this contract gives the
# column, and type sum, minimum, and maximum of it. README.md beside
# this file says what it stands on.
#
# It runs before the schema render: it gives the column the Money in
# place of the Integer the scan read, and declares the codec.
#
# Boundary: this file reads the models' class bodies and the scan's
# columns. It loads no gem and no file of the application; its
# conformance runs the application's codec, and the contract compares
# the codec it ran with the application's file.

module Contracts
  class Money < Contract
    about "An integer column that a model reads with Money::Type is a Money, and its sum, minimum, and maximum give a Money back."
    after "typed_ids"

    stands_on "activemodel",
      "lib/active_model/attribute_registration.rb" => [
        "ActiveModel::AttributeRegistration::ClassMethods#attribute: def attribute(name, type = nil, default: (no_default = true), **options)",
        "ActiveModel::AttributeRegistration::ClassMethods#attribute: type = resolve_type_name(type, **options) if type.is_a?(Symbol)"
      ]
    stands_on "activerecord",
      "lib/active_record/relation/calculations.rb" => [
        "ActiveRecord::Calculations#sum: def sum(initial_value_or_column = 0, &block)",
        "ActiveRecord::Calculations#calculate: result = group_values.any? ? Hash.new : 0",
        "ActiveRecord::Calculations#calculate: result = group_values.any? ? Hash.new : nil",
        "ActiveRecord::Calculations#type_cast_calculated_value: type.deserialize(value || 0)",
        "ActiveRecord::Calculations#type_cast_calculated_value: type.deserialize(value)",
        "ActiveRecord::Calculations#execute_simple_calculation: type_cast_calculated_value(result.cast_values.first, operation, type)"
      ]
    at_run_time "attribute_types",
      assumed: "no attribute call after the class body, and no gem, gives the column another type than the class body's"
    observed_by "money_conformance"
    # The codec is the application's own class. The conformance runs the
    # application's codec, and the contract holds it to this file.
    CODEC = "app/models/money.rb"
    asks(CODEC) { Digest::SHA256.hexdigest(_1) }
    assumes "the money codec source matches the checked implementation",
      "integer payloads of cents", "standard ungrouped calculations and attribute dispatch"

    # The scan leaves a column that the class body reads with `attribute`
    # ("explicit model definition"), so the contract gives one that has
    # no type yet.
    def self.write(page)
      models = page.models
      codec = page.asked[CODEC] or page.stop("no local money codec")
      page.stop("money codec source differs from the application's") unless Digest::SHA256.hexdigest(page.files.fetch(CODEC)) == codec
      definitions = PortableSchema.model_nodes(page.files.select { |path, _| path.start_with?("app/", "lib/") }).fetch("Money", [])
      page.stop("money codec has another class declaration") unless definitions.map(&:first) == [CODEC]
      fields = bindings(page.files, models.map(&:row))
      return if fields.empty?
      page.observed(codec:)
      fields.each do |field|
        model = models.find { _1.name == field.fetch(:owner) }
        model.column(field.fetch(:field)).gives(field.fetch(:read), input_type: field.fetch(:input), codec: :money)
      end
      # The typed ids read the same declaration of `attribute`; the stage
      # that comes first writes it.
      page.add((page.wrote("typed_ids") ? "" : PortableCustomAttributes.signatures) + SIGNATURES)
      page.note(fields:)
    end

    def self.certify(lean, report, signatures)
      report.fetch("fields").each do |row|
        owner, field = row.values_at("owner", "field")
        raise "Changed money reader #{owner}##{field}" unless signatures.returns(owner, field) == "::Money?"
      end
      raise "Changed money codec" unless signatures.returns("Money", "cents") == "::Integer"
      seen = report.fetch("observations")
      money = ->(name) { seen.fetch(name).then { raise "#{name} is no Money" unless _1["kind"] == "money"; _1.fetch("cents") } }
      read, total, empty = money.("read"), money.("sum"), money.("empty_sql_sum")
      raise "Changed money observations" unless money.("addition") == total && money.("contradiction_sum") == empty &&
        seen.fetch("null_relation_sum") == { "kind" => "integer", "value" => 0 } &&
        %w[null_relation_maximum empty_sql_minimum missing_value].all? { seen.fetch(_1) == { "kind" => "nil" } }
      lean.state "sum (.sql (some #{total})) = .amount ⟨#{total}⟩", by: "normal_sql_sum_decodes #{total}",
        about: "A sum over rows decodes the SQL result as a Money."
      lean.state "sum (.sql none) = .amount ⟨#{empty}⟩", by: Lean::DECIDED,
        about: "A sum over no rows is a Money of 0."
      lean.state "sum .noneRelation = .rawZero", by: Lean::DECIDED,
        about: "A none relation runs no query, and its sum is the Integer 0."
      lean.state "sum (.sql none) ≠ sum .noneRelation", by: "empty_sql_and_none_have_distinct_sum_types",
        about: "So a sum is a Money or 0."
      lean.state "extreme (.sql none) = none ∧ extreme .noneRelation = none", by: "empty_extremes_are_missing",
        about: "A minimum or a maximum over no rows is nil."
      lean.state "(add ⟨#{read}⟩ ⟨#{total - read}⟩).cents = #{total}", by: Lean::DECIDED,
        about: "Adding two Money adds their cents."
    end

    SIGNATURES = <<~RBS
      class ::Money
        def initialize: (::Integer) -> void
        def cents: () -> ::Integer
        def +: (::Money) -> ::Money
        def ==: (::Object) -> bool

        class Type < ::ActiveModel::Type::Value
          def type: () -> :integer
          def cast: (::Money | ::Integer | ::String | nil) -> ::Money?
          def serialize: (::Money | ::Integer | ::String | nil) -> ::Integer?
          def deserialize: (::Integer | ::String | nil) -> ::Money?
        end
      end
    RBS

    class << self
      def attribute(call)
        return unless call.name == :attribute && !call.receiver && !call.block
        args = call.arguments&.arguments
        return unless args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
        type = args.last
        return unless type.is_a?(Prism::CallNode) && type.name == :new && type.receiver&.slice == "Money::Type" &&
          !type.arguments && !type.block && !type.safe_navigation?
        args.first.unescaped
      end

      # The integer columns that a model reads with the money codec, and
      # that the class body names nowhere else.
      def bindings(files, models)
        groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
        models.flat_map do |model|
          owner = model.fetch(:owner)
          node = groups.fetch(owner).first.last
          statements = node.body&.body || []
          calls = statements.grep(Prism::CallNode)
          calls.filter_map do |call|
            name = attribute(call) or next
            matching = calls.select do |other|
              %i[attribute enum serialize normalizes encrypts store attr_reader attr_accessor alias_attribute].include?(other.name) &&
                (other.arguments&.arguments || []).any? { PortableSchema.literal(_1) == name }
            end
            column = model.fetch(:columns).find { _1[:name] == name }
            overridden = statements.grep(Prism::DefNode).any? { %W[#{name} #{name}=].include?(_1.name.to_s) }
            next unless matching.one? && !overridden && column && %i[integer bigint].include?(column[:kind])
            { owner:, field: name, path: model.fetch(:path), line: call.location.start_line,
              read: "::Money?", input: "(::Money | ::Integer)?" }
          end
        end
      end
    end
  end
end

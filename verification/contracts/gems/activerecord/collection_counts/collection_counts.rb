# frozen_string_literal: true

# A column expression on an ungrouped collection gives an integer.
# Read the direct association edges and the booted default scope flag.
# Leave query relations and calls with blocks to their own declarations.

require_relative "../../../contract"

module Contracts
  class CollectionCounts < Contract
    about "A plain collection counts a column expression and gives an Integer."
    after "reader_expressions"
    stands_on "activerecord",
      "lib/active_record/relation/calculations.rb" => [
        "ActiveRecord::Calculations#count: calculate(:count, column_name)",
        "ActiveRecord::Calculations#calculate: result = group_values.any? ? Hash.new : 0",
        "ActiveRecord::Calculations#perform_calculation: execute_simple_calculation(operation, column_name, distinct)",
        "ActiveRecord::Calculations#execute_simple_calculation: type_cast_calculated_value(result.cast_values.first, operation, type)",
        "ActiveRecord::Calculations#type_cast_calculated_value: value.to_i"
      ]
    at_run_time "the grouping of the collection",
      guarded: "all direct associations sharing the interface lack a scope and the booted target has no default scope"
    at_run_time "the rows and the adapter's count",
      free: "the simple count casts the result to an Integer even when no row matches"
    observed_by "collection_counts_conformance"
    assumes "the collection uses Active Record's synchronous count and the application does not replace its association scope"

    SEEN = { plain: 2, empty: 0, grouped: true, block_refused: true }.freeze
    COUNT = "  def count: () -> ::Integer\n"
    EXPRESSION = "           | (::String) -> ::Integer\n"

    # All plain readers for one target use the same interface. Even one
    # scoped reader could make the result a hash for that interface.
    def self.targets(models)
      edges = models.flat_map { _1.fetch(:associations) }.group_by { _1[:type] }
      models.filter_map do |model|
        name = model.fetch(:owner)
        readers = edges["::#{name}::_Rows"]
        next unless model[:default_scoped] == false && readers && readers.all? do |edge|
          edge[:kind].to_s == "has_many" && edge[:target] == name && !edge[:through] && !edge[:scoped] && !edge[:polymorphic_as]
        end
        { name:, default_scoped: model[:default_scoped], scopes: readers.map { !!_1[:scoped] } }
      end
    end

    def self.write(page)
      rows = targets(page.report.fetch(:models))
      return if rows.empty?
      page.observed(**SEEN)
      written = rows.select do |row|
        declaration = /^interface ::#{Regexp.escape(row.fetch(:name))}::_Rows\n.*?^end$/m
        body = page.text[declaration]
        next unless body&.include?(COUNT)
        page.rewrite { |text| text.sub(declaration) { body.sub(COUNT, COUNT + EXPRESSION) } }
      end
      page.note(rows: written)
    end

    def self.examples(probe, report)
      type = "::#{report.fetch('rows').first.fetch('name')}::_Rows"
      probe.accepts 'rows.count("distinct id")', rows: type, as: "::Integer"
      probe.refuses 'rows.count("distinct id")', rows: type, as: "::String"
    end

    def self.certify(lean, report, signatures)
      report.fetch("rows").each do |row|
        owner = "#{row.fetch('name')}::_Rows"
        types = signatures.overloads(owner, :count, kind: :instance)
        lean.decide "accepts", row.fetch("default_scoped"), lean.list(row.fetch("scopes")), lean.words(types),
          about: "The count on #{owner} keeps the plain form and takes a String without a block."
      end
    end
  end
end

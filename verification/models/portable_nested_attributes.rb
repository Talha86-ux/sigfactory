# frozen_string_literal: true

require_relative "portable_schema"

module PortableNestedAttributes
  def self.declaration(call)
    return unless call.name == :accepts_nested_attributes_for && !call.receiver && !call.block
    args = call.arguments&.arguments
    return unless args&.one? && args.first.is_a?(Prism::SymbolNode)
    PortableSchema.literal(args.first)
  end

  def self.scan(model, klass, models, contracts, observation)
    return [] unless observation["nested_attributes"]
    statements = klass.body&.body || []
    defined = statements.grep(Prism::DefNode).reject(&:receiver).map { _1.name.to_s }
    existing = model.fetch(:columns) + model.fetch(:associations)
    calls = statements.grep(Prism::CallNode).filter_map do |call|
      name = declaration(call)
      [name, call.location.start_line] if name
    end
    calls.group_by(&:first).values.filter_map do |group|
      next unless group.one?
      association, line = group.first
      edge = model.fetch(:associations).find { _1[:name] == association && PortableSchema.direct_collection?(_1) }
      next unless edge && contracts.any? { _1[:name] == association && _1[:target] == edge[:target] }
      field = "#{association}_attributes"
      next if existing.any? { _1[:name] == field } || defined.include?("#{field}=")
      target = models.fetch(edge.fetch(:target))
      columns = target.fetch(:columns).filter_map do |column|
        key = column.fetch(:name)
        next if key == edge.fetch(:foreign_key) || !column[:type] || key == "type"
        type = column.fetch(:input_type, column[:type])
        if key == "id"
          next unless type == "::Integer?"
          type = "(::Integer | ::String)?"
        end
        [key, type]
      end.to_h
      next if columns.empty?
      record = "#{association}_nested_attributes"
      owner = model.fetch(:owner)
      { association:, field:, record:, line:, target: target.fetch(:owner), columns:,
        input: "::Array[::#{owner}::#{record}]",
        assumptions: ["Default collection nested-attribute options and a direct association",
          "Array payloads, known physical fields and ordinary assignment and autosave"] }
    end
  end

  def self.members(rows)
    return "" if rows.empty?
    macros = rows.map { "(:#{_1.fetch(:association)}) -> void" }
    writers = rows.map do |row|
      attributes = row.fetch(:columns).map { |key, type| "?#{key}: #{type}" }.join(", ")
      "  type #{row.fetch(:record)} = { #{attributes} }\n  def #{row.fetch(:field)}=: (#{row.fetch(:input)}) -> void\n"
    end.join
    "  def self.accepts_nested_attributes_for: #{macros.join("\n    | ")}\n#{writers}"
  end

  def self.probe(signature, models)
    model = models.find { _1.fetch(:nested_attributes).any? && _1[:class_create] && _1[:class_where] }
    return { accepted: 0, rejected: 0 } unless model
    owner = "::#{model.fetch(:name)}"
    field = model.fetch(:nested_attributes).first.fetch(:field)
    ruby = <<~RUBY
      class SigfactoryNestedAttributesProbe
        def assign(owner)
          owner.#{field} = [{}]
        end
        def build = #{owner}.create!(#{field}: [{}])
        def bad_payload = #{owner}.create!(#{field}: "wrong")
        def bad_query = #{owner}.where(#{field}: [{ id: 1 }])
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryNestedAttributesProbe
        def assign: (#{owner}) -> void
        def build: () -> #{owner}
        def bad_payload: () -> #{owner}
        def bad_query: () -> #{owner}::_Query
      end
    RBS
    actual = Portable.measure({ "app/nested_attributes_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    # where also takes a SQL fragment, so a wrong key matches no overload.
    expected = [[6, "Ruby::UnresolvedOverloading"], [7, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected nested attribute diagnostics #{actual}" unless actual.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: expected.size }
  end
end

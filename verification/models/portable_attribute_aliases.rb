# frozen_string_literal: true

require_relative "portable_schema"

module PortableAttributeAliases
  def self.declaration(call)
    return unless call.name == :alias_attribute && !call.receiver && !call.block
    args = call.arguments&.arguments
    return unless args&.size == 2
    name, column = args.map { PortableSchema.literal(_1) }
    { name:, column:, line: call.location.start_line } if name && column && name != column
  end

  def self.scan(model, klass, observation)
    conformance = observation["attribute_alias"]
    return [] unless conformance
    statements = klass.body&.body || []
    columns = model.fetch(:columns)
    physical = columns.filter_map do |col|
      col[:name] if %i[string text].include?(col[:kind]) && col[:type] == "::String?" && !col[:normalization] && !col[:codec]
    end
    blocked = model.fetch(:blocked) + conformance.fetch("reserved") + (columns + model.fetch(:associations)).filter_map { _1[:name] }
    writes = statements.grep(Prism::DefNode).reject(&:receiver).map { _1.name.to_s }
    ruby_aliases = statements.grep(Prism::AliasMethodNode).filter_map { PortableSchema.literal(_1.new_name) }
    blocked += writes + ruby_aliases
    aliases = statements.grep(Prism::CallNode).filter_map { declaration(_1) }
    aliases.group_by { _1.fetch(:name) }.values.filter_map do |entries|
      next unless entries.one?
      row = entries.first
      name, column = row.values_at(:name, :column)
      next if blocked.include?(name) || blocked.include?("#{name}=") || !physical.include?(column)
      row.merge(assumptions: ["Ordinary Active Record attribute methods and alias lookup",
        "Direct aliases of physical string or text columns without later overrides"])
    end
  end

  def self.members(rows)
    return "" if rows.empty?
    overloads = rows.map { "(:#{_1.fetch(:name)}, :#{_1.fetch(:column)}) -> void" }
    readers = rows.map do |row|
      name = row.fetch(:name)
      "  def #{name}: () -> ::String?\n  def #{name}=: (::String?) -> void\n"
    end.join
    "  def self.alias_attribute: #{overloads.join("\n    | ")}\n#{readers}"
  end

  def self.probe(signature, models)
    model = models.find { _1.fetch(:aliases).any? && _1[:class_create] && _1[:class_where] }
    return { accepted: 0, rejected: 0 } unless model
    owner = "::#{model.fetch(:name)}"
    name = model.fetch(:aliases).first.fetch(:name)
    ruby = <<~RUBY
      class SigfactoryAttributeAliasProbe
        def write(record)
          record.#{name} = nil
          record.#{name}
        end
        def build = #{owner}.create!(#{name}: "hello")
        def pluck = #{owner}.where(#{name}: "hello").pluck(:#{name})
        def wrong = #{owner}.where(#{name}: "hello").pluck(:#{name})
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryAttributeAliasProbe
        def write: (#{owner}) -> ::String?
        def build: () -> #{owner}
        def pluck: () -> ::Array[::String?]
        def wrong: () -> ::Array[::Integer?]
      end
    RBS
    actual = Portable.measure({ "app/attribute_alias_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[8, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected attribute alias diagnostics #{actual}" unless actual.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 3, rejected: expected.size }
  end
end

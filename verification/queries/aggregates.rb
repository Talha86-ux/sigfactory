# frozen_string_literal: true

# A bounded inference rule for a nullable integer decoder wrapping one
# stored argument. The Rails control flow is a versioned trust boundary.
require_relative "../dependencies/inventory"
require "json"

module Aggregates
  CALCULATIONS = "lib/active_record/relation/calculations.rb"
  REVIEWED = "22a86735dab34de643d12c589c8091861ff5a208d5d52c2257f66a3dbc59efab"

  def self.framework!(trace, source, cache)
    gem = source.fetch("gems").find { _1["id"] == trace.fetch("gem") }
    file = File.join(cache, "#{gem.fetch('id')}.gem")
    raise unless Digest::SHA256.file(file).hexdigest == gem.fetch("sha256")
    code = nil
    Inventory.sources(file) { |path, entry| code = entry.read if path == CALCULATIONS }
    raise "Review changed sum branches" unless Digest::SHA256.hexdigest(code) == REVIEWED
    trace.fetch("methods").each do |name, m|
      raise unless m["owner"] == "ActiveRecord::Calculations" && m["sha256"] == REVIEWED && m["path"] == CALCULATIONS
      raise unless code.lines.fetch(m["line"] - 1).strip.start_with?("def #{name}(")
    end
  end

  def self.patterns(name, reader)
    raise unless name.match?(/\A[A-Z]\w*\z/) && reader.match?(/\A[a-z_]\w*\z/)
    Prism.parse(<<~RUBY).value.statements.body
      def type = :integer
      def cast(value)
        case value
        when #{name} then value
        when Integer then #{name}.new(value)
        end
      end
      def serialize(value) = cast(value)&.#{reader}
      def deserialize(value) = value.nil? ? nil : #{name}.new(Integer(value))
    RUBY
  end

  def self.infer(code, item, methods)
    name = item.fetch("owner")
    raise unless item.fetch("positionals").one? && item["slot"] == 0 && item["keywords"].empty? && !item["default"]
    tree = Prism.parse(code)
    raise unless tree.success?
    wrapper = tree.value.statements.body.grep(Prism::ClassNode).find { _1.constant_path.slice == name }
    nested = wrapper.body.body.grep(Prism::ClassNode).find { _1.constant_path.slice == "Type" }
    raise unless nested.superclass.slice == "ActiveModel::Type::Value"
    defs = nested.body.body
    expected = patterns(name, item.fetch("reader"))
    raise "Unsupported decoder" unless defs.size == expected.size
    expected.zip(defs).each do |pattern, actual|
      raise "Changed conversion #{pattern.name}" unless pattern === actual
      m = methods.fetch(pattern.name.to_s)
      raise unless m["owner"] == "#{name}::Type" && m["line"] == actual.location.start_line
      raise unless m["path"] == item["path"] && m["sha256"] == item["sha256"] && m["sha256"] == Digest::SHA256.hexdigest(code)
    end
    decoded = "::#{name}[::Integer]"
    rbs = <<~RBS
      class ::#{name}::Type
        def type: () -> :integer
        def cast: [A] (::#{name}[A]) -> ::#{name}[A]
                | (::Integer) -> #{decoded}
                | (nil) -> nil
                | [A] (::#{name}[A] | ::Integer | nil) -> (::#{name}[A] | #{decoded} | nil)
        def serialize: [A] (::#{name}[A]) -> A
                     | (::Integer) -> ::Integer
                     | (nil) -> nil
        def deserialize: (::Integer | ::String) -> #{decoded}
                       | (nil) -> nil
      end
    RBS
    { decoded:, scalar_sum: "#{decoded} | 0", rbs: }
  end

  def self.generate(dir, cache)
    trace = JSON.parse(File.read("#{dir}/aggregates.json"))
    source = JSON.parse(File.read("#{dir}/source.json"))
    framework!(trace, source, cache)
    attrs = JSON.parse(File.read("#{dir}/app/models.json")).dig("inventory", "Order", "attributes")
    type = attrs.fetch("total").fetch("type")
    constructors = JSON.parse(File.read("#{dir}/app/constructors.json")).fetch("verified")
    item = constructors.find { "#{_1['owner']}::Type" == type }
    code = File.read(File.expand_path("../../test/fixture/shop/#{item.fetch('path')}", __dir__))
    rule = infer(code, item, trace.fetch("conversions"))
    File.write("#{dir}/conversions.rbs", rule.fetch(:rbs))
    report = rule.merge(column: "Order.total", framework: REVIEWED,
                        conditions: ["Synchronous ungrouped sum, no block", "No custom SELECT or SQL expression",
                                     "Ordinary Integer conversion and stored argument", "Successful return only"])
    File.write("#{dir}/aggregate_rule.json", JSON.pretty_generate(report))
  end
end

Aggregates.generate(*ARGV) if $PROGRAM_NAME == __FILE__

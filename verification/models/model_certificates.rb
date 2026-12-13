# frozen_string_literal: true

# Reparse both outputs only after generating the isolated environment.
# The production fixture must never feed the inferred model signatures.
require "json"
require "rbs"
require "digest"

module ModelCertificates
  def self.result(text, owner, name, column = nil)
    decl = RBS::Parser.parse_signature(text).last.find { _1.name.to_s == owner }
    member = decl.members.find { _1.is_a?(RBS::AST::Members::MethodDefinition) && _1.name == name }
    methods = member.overloads.map { _1.method_type.type }.select do |type|
      type.required_positionals.map { _1.type.to_s } == (column ? [column.inspect] : [])
    end
    raise "Missing or ambiguous #{owner} #{name}" unless methods.one?

    methods.first.return_type
  end

  def self.labels(type)
    raise "Missing nil" unless type.is_a?(RBS::Types::Optional)
    alternatives = type.type.is_a?(RBS::Types::Union) ? type.type.types : [type.type]

    alternatives.map do |item|
      raise "Expected string" unless item.is_a?(RBS::Types::Literal) && item.literal.is_a?(String)
      item.literal
    end
  end

  def self.proof(mapping, labels)
    raise "Expected all and only mapped labels" unless mapping.keys.sort == labels.sort
    raise "Unsupported literal" unless (labels + mapping.values).all? { _1.is_a?(String) && _1.match?(/\A[a-z_]+\z/) }

    rows = mapping.map { |k, v| "(#{k.inspect}, #{v.inspect})" }.join(", ")
    <<~LEAN
      import Enum
      open Sigfactory.Enum
      def shopMapping : Mapping := [#{rows}]
      def statusLabels : List String := #{labels.inspect}
      theorem shopStatus (value : String) :
          read value shopMapping = none ∨ ∃ k ∈ statusLabels, read value shopMapping = some k :=
        covered shopMapping statusLabels (by decide) value
    LEAN
  end
end

if $PROGRAM_NAME == __FILE__
  app = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(app, "models.json")))
  text = File.read(File.join(app, "models.rbs"))
  raise unless Digest::SHA256.hexdigest(text) == report.fetch("rbs_sha256")
  fixture = File.expand_path("../../test/fixture/shop/sig/sigfactory", __dir__)
  order = File.read(File.join(fixture, "order.rbs"))
  item = File.read(File.join(fixture, "line_item.rbs"))
  check = ModelCertificates
  status = check.result(text, "::Order", :status)
  raise unless check.result(order, "::Order::_Record", :status) == status
  [text, order].each do |rbs|
    raise unless check.result(rbs, "::Order", :pluck, :status) == RBS::Parser.parse_type("::Array[#{status}]")
  end
  %w[::Order::ActiveRecord_Relation ::Order::ActiveRecord_Associations_CollectionProxy].each do |owner|
    raise unless check.result(order, owner, :pluck, :status) == RBS::Parser.parse_type("::Array[#{status}]")
  end
  { "::LineItem::_Items" => "::LineItem::ActiveRecord_Associations_CollectionProxy",
    "::LineItem::_SQL" => "::LineItem::ActiveRecord_Relation" }.each do |owner, production|
    expected = RBS::Parser.parse_type(owner.end_with?("_Items") ? "::Array[::String?]" : "::Array[::String]")
    raise unless check.result(text, owner, :pluck, :sku) == expected
    raise unless check.result(item, production, :pluck, :sku) == expected
  end
  File.write(File.join(app, "Status.lean"), check.proof(report.fetch("mapping"), check.labels(status)))
end

# frozen_string_literal: true

# Prism helpers for the calls a model's body makes, which the named scope
# contract (contracts/gems/activerecord/named_scopes), the concern stage,
# and the singular association stage share.
#
# Boundary: this file reads Prism nodes and knows no model, gem, or
# signature.

require_relative "../models/portable_schema"

module PortableNamedScopes
  def self.implicit_call?(node, name)
    node.is_a?(Prism::CallNode) && node.name == name && !node.receiver && !node.block && !node.safe_navigation?
  end

  def self.single(body)
    body.body.first if body.is_a?(Prism::StatementsNode) && body.body.one?
  end

  def self.keywords(call)
    args = call.arguments&.arguments
    return unless args&.one? && args.first.is_a?(Prism::KeywordHashNode)
    pairs = args.first.elements.map do |entry|
      return unless entry.is_a?(Prism::AssocNode) && entry.key.is_a?(Prism::SymbolNode)
      key = entry.key.unescaped
      return unless PortableSchema::IDENT.match?(key)
      [key, entry.value]
    end
    pairs.to_h if pairs.uniq(&:first).size == pairs.size && pairs.any?
  end
end

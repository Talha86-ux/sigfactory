# frozen_string_literal: true

# The shape of a call that a class body or a block makes: a call of a
# name on self with no block, the one statement of a body, and the literal
# keywords of a call's one hash.
#
# Boundary: this file reads Prism nodes and knows no model, gem, or
# signature.

require_relative "schema"

module BodyCalls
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
      return unless Schema::IDENT.match?(key)
      [key, entry.value]
    end
    pairs.to_h if pairs.uniq(&:first).size == pairs.size && pairs.any?
  end
end

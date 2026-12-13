# frozen_string_literal: true

# Collect possible definitions under lexical branches. No predicate is
# evaluated. Visibility, dispatch and the selected branch need a live boot.
require_relative "readers"
require_relative "../../lib/sigfactory/outline"
require "digest"

module Guarded
  def self.find(tree, path, source)
    rows = []
    walk(tree.statements, [], nil, false, [], rows)
    unless rows.empty?
      locations = Hash.new(0)
      tree.breadth_first_search do |node|
        locations[[node.name.to_s, node.location.start_line]] += 1 if node.is_a?(Prism::DefNode)
        false
      end
      digest = Digest::SHA256.hexdigest(source)
      rows.each do |row|
        row.merge!(path:, source_sha256: digest, unique_line: locations[row.values_at(:name, :line)] == 1)
        row[:evidence]&.merge!(source_sha256: digest, guards: row[:guards])
      end
    end
    rows
  end

  def self.walk(node, nesting, kind, singleton, guards, rows)
    case node
    when Prism::StatementsNode
      node.body.each { walk(_1, nesting, kind, singleton, guards, rows) }
    when Prism::ClassNode, Prism::ModuleNode
      path = node.constant_path.slice
      return unless path.match?(/\A(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*\z/)
      owner = path.start_with?("::") ? [] : nesting
      walk(node.body, owner + [path.delete_prefix("::")], node.is_a?(Prism::ClassNode) ? "class" : "module", false, guards, rows)
    when Prism::SingletonClassNode
      walk(node.body, nesting, kind, true, guards, rows) if !singleton && node.expression.is_a?(Prism::SelfNode)
    when Prism::IfNode, Prism::UnlessNode
      tag = { line: node.location.start_line, kind: node.type.to_s, condition: node.predicate.slice }
      walk(node.statements, nesting, kind, singleton, guards + [tag.merge(arm: "then")], rows)
      other = node.is_a?(Prism::IfNode) ? node.subsequent : node.else_clause
      walk(other, nesting, kind, singleton, guards + [tag.merge(arm: "else")], rows)
    when Prism::ElseNode
      walk(node.statements, nesting, kind, singleton, guards, rows)
    when Prism::CaseNode
      node.conditions.each_with_index do |branch, index|
        tag = { line: branch.location.start_line, kind: "when", condition: branch.conditions.map(&:slice), arm: index }
        walk(branch.statements, nesting, kind, singleton, guards + [tag], rows)
      end
      tag = { line: node.location.start_line, kind: "case", arm: "else" }
      walk(node.else_clause, nesting, kind, singleton, guards + [tag], rows)
    when Prism::DefNode
      return if guards.empty? || nesting.empty?
      return if node.receiver && (singleton || !node.receiver.is_a?(Prism::SelfNode))
      # Reuse the ordinary parameter extractor. A slice with incomplete
      # syntax (such as a detached heredoc) remains explicitly unresolved.
      parsed = Sigfactory::Outline.of("class Sample\n#{node.slice}\nend").first
      method = parsed&.defined_methods&.find { _1.name == node.name.to_s }
      rows << { owner: nesting.join("::"), kind:, singleton: singleton || !!node.receiver,
                name: node.name.to_s, parameters: method&.to_json_value&.fetch(:parameters),
                line: node.location.start_line, guards:, evidence: Readers.infer(node, {}) }.compact
    end
  end
end

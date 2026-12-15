# frozen_string_literal: true

# What the routes contract asks about an application's controllers and
# tests: the literal keywords that a call of a path helper passes, which
# the conformance tries as query keys.
#
# Boundary: this file reads source text. It loads no gem.

require "digest"
require_relative "../../../../models/portable_schema"
require_relative "../../../../application/controllers"

module RouteQueries
  KEY = /\A[a-z_][a-z_0-9]*\z/
  HELPER = /\A[a-z_][a-z_0-9]*_path\z/
  # Test classes whose route helpers are the app's: an integration test, and a
  # controller test, which forwards a route name to its controller.
  TEST_CASES = %w[ActionDispatch::IntegrationTest ActionController::TestCase].freeze

  def self.instance_body(node)
    case node
    when Prism::DefNode
      node.body unless node.receiver
    when Prism::CallNode
      node.block.body if !node.receiver && %i[test setup].include?(node.name) && node.block.is_a?(Prism::BlockNode)
    end
  end

  def self.literal_keywords(call)
    args = call.arguments&.arguments
    return [] unless args&.last.is_a?(Prism::KeywordHashNode) && !call.block
    pairs = args.last.elements
    return [] unless pairs.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) }
    keys = pairs.map { _1.key.unescaped }
    return [] unless keys.uniq == keys
    pairs.filter_map do |pair|
      key = pair.key.unescaped
      key if KEY.match?(key) && !%w[format anchor].include?(key) && pair.value.is_a?(Prism::StringNode)
    end
  end

  def self.find_calls(body, path)
    todo = [body]
    calls = []
    until todo.empty?
      node = todo.pop
      next if node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::DefNode)
      if node.is_a?(Prism::CallNode) && !node.receiver && HELPER.match?(node.name.to_s)
        literal_keywords(node).each do |key|
          calls << { helper: node.name.to_s, key:, path:, line: node.location.start_line }
        end
      end
      todo.concat(node.compact_child_nodes.reverse)
    end
    calls
  end

  def self.call_sites(files)
    files = files.select { |path, _| path.start_with?("app/controllers/", "test/") }
    controllers = Controllers.of(files).map { _1.fetch(:owner) }
    owners = PortableSchema.model_nodes(files)
    owners.flat_map do |owner, definitions|
      next [] unless definitions.one?
      path, klass = definitions.first
      next [] unless controllers.include?(owner) ||
        (path.start_with?("test/") && TEST_CASES.include?(klass.superclass&.slice))
      calls = (klass.body&.body || []).filter_map { instance_body(_1) }.flat_map { find_calls(_1, path) }
      digest = Digest::SHA256.hexdigest(files.fetch(path))
      calls.map { _1.merge(sha256: digest) }
    end.sort_by { _1.values_at(:helper, :key, :path, :line) }
  end
end

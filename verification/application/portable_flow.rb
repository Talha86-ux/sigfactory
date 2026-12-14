# frozen_string_literal: true

# The shared part of the flow contract (contracts/gems/activerecord/flow):
# what one call gives under the fixture and finder rules, a fixture label
# or a single-key find_by, which the effect, action, and scalar stages
# read as well. The contract itself is in its folder.

require_relative "../models/portable_schema"

module PortableFlow
  def self.result(call, fixtures, bindings, models)
    return unless call.is_a?(Prism::CallNode) && !call.block && !call.safe_navigation?
    args = call.arguments&.arguments
    return unless args&.one?
    if !call.receiver && (fixture = fixtures[call.name.to_s])
      key = args.first
      return unless key.is_a?(Prism::SymbolNode) && fixture.fetch(:labels).include?(key.unescaped)
      return { via: "fixture", table: call.name.to_s, key: key.unescaped, owner: fixture.fetch(:owner), optional: false }
    end
    return unless %i[find_by find_by!].include?(call.name)
    return unless args.first.is_a?(Prism::KeywordHashNode) && args.first.elements.one?
    kv = args.first.elements.first
    return unless kv.is_a?(Prism::AssocNode) && kv.key.is_a?(Prism::SymbolNode)
    key = kv.key.unescaped
    receiver = call.receiver
    if receiver.is_a?(Prism::ConstantReadNode)
      model = models[receiver.name.to_s]
    elsif receiver.is_a?(Prism::CallNode) && !receiver.arguments && !receiver.block &&
          !receiver.safe_navigation? && receiver.receiver.is_a?(Prism::InstanceVariableReadNode)
      prior = bindings[receiver.receiver.name]
      return unless prior && !prior[:optional]
      edge = models.fetch(prior[:owner])[:associations].find do |candidate|
        candidate[:name] == receiver.name.to_s && PortableSchema.direct_collection?(candidate)
      end
      model = models[edge[:target]] if edge
    end
    return unless model && model[:columns].any? { _1[:name] == key && _1[:type] }
    { via: call.name.to_s, owner: model[:owner], optional: call.name == :find_by, key: }
  end
end

# frozen_string_literal: true

# A foreign-key comparison supplies a candidate parameter domain, not a
# unique runtime class. Accept only a single lexical block and direct reads.
require_relative "../models/portable_schema"

module PortablePredicates
  def self.parameter(params)
    return unless params.is_a?(Prism::ParametersNode) && params.compact_child_nodes.one?
    param = params.requireds.first
    param.name if param.is_a?(Prism::RequiredParameterNode)
  end

  def self.read(node, name, depth)
    return unless node.is_a?(Prism::CallNode) && !node.arguments && !node.block && !node.safe_navigation?
    receiver = node.receiver
    return unless receiver.is_a?(Prism::LocalVariableReadNode) && receiver.name == name && receiver.depth == depth
    node.name.to_s
  end

  def self.infer(method, model, models)
    return if method.receiver || !method.name.match?(/\A[a-z_]\w*[?!]?\z/)
    input = parameter(method.parameters) or return
    return unless method.body.is_a?(Prism::StatementsNode) && method.body.body.one?
    expression = method.body.body.first
    return unless expression.is_a?(Prism::CallNode) && !expression.arguments
    projection = expression.safe_navigation?
    call = projection ? expression.receiver : expression
    return unless call.is_a?(Prism::CallNode) && call.name == (projection ? :find : :any?)
    return if call.arguments || call.safe_navigation? || (projection && expression.block)
    collection = call.receiver
    return unless collection.is_a?(Prism::CallNode) && !collection.receiver && !collection.arguments && !collection.block
    block = call.block
    return unless block.is_a?(Prism::BlockNode) && block.body.is_a?(Prism::StatementsNode) && block.body.body.one?
    return unless block.parameters.is_a?(Prism::BlockParametersNode)
    local = parameter(block.parameters.parameters) or return
    compare = block.body.body.first
    return unless compare.is_a?(Prism::CallNode) && compare.name == :== && !compare.block && compare.arguments&.arguments&.one?
    fk = read(compare.receiver, local, 0) or return
    return unless read(compare.arguments.arguments.first, input, 1) == "id"
    edge = model.fetch(:associations).find { _1[:kind] == :has_many && _1[:type] && _1[:name] == collection.name.to_s }
    return unless edge
    item = models.fetch(edge[:target])
    links = item.fetch(:associations).select { _1[:kind] == :belongs_to && !_1[:polymorphic] && _1[:type] && _1[:foreign_key] == fk }
    return unless links.one?
    target = models.fetch(links.first.fetch(:target))
    foreign = item[:columns].find { _1[:name] == fk && _1[:type] }
    key = target[:columns].find { _1[:name] == "id" && _1[:type] }
    return unless foreign && key && foreign[:type] == key[:type]
    result = "bool"
    if projection
      field = item[:columns].find { _1[:name] == expression.name.to_s && _1[:type] }
      return unless field && field[:type].end_with?("?")
      result = field[:type]
    end
    { name: method.name.to_s, line: method.location.start_line, owner: model[:owner], collection: edge[:name],
      item: item[:owner], operation: call.name.to_s, key: fk, parameter: target[:owner],
      reader: projection ? expression.name.to_s : nil, result: }
  end

  def self.render(files, report, text)
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/") }, true)
    models = report[:models].to_h { [_1[:owner], _1] }
    rows = []
    models.each do |name, model|
      node = groups.fetch(name).first.last
      body = node.body&.body || []
      defs = body.grep(Prism::DefNode).reject(&:receiver).group_by(&:name)
      members = []
      body.each do |stmt|
        break if stmt.is_a?(Prism::CallNode) && %i[private protected].include?(stmt.name)
        next unless stmt.is_a?(Prism::DefNode) && defs.fetch(stmt.name, []).one?
        row = infer(stmt, model, models) or next
        rows << row
        members << "  def #{row[:name]}: (::#{row[:parameter]}) -> #{row[:result]}"
      end
      text += "class ::#{name}\n#{members.join("\n")}\nend\n" unless members.empty?
    end
    [text, rows]
  end
end

# frozen_string_literal: true

# The contract of association predicates: a one-line method of a model
# that compares a foreign key of a `has_many` item with the `id` of its
# one parameter, by `any?` or by `find` and a reader. README.md beside
# this file says what it stands on.
#
# Boundary: this file reads the application's checked files and the
# models that the model stage reported, and writes signatures. It loads
# no gem of the application.

require "prism"
require_relative "../../contract"
require "readers/schema"

module Contracts
  class Predicates < Contract
    about "A one-line model method that compares a foreign key of a has_many item with the id of its one parameter takes the record that key belongs to, and gives bool, or the item's reader type."
    # Where the chain typed these methods: after the updates, before the
    # actions and the effects, which read them.
    after "updates"

    assumes "the item's foreign key column and the target's id column hold values of the one type that the schema gives both",
      "a foreign-key comparison gives a candidate parameter class, not the one class a caller passes at run time"

    def self.write(page)
      rows, added = rows(page.files, page.report)
      # The probes of the chain read the rows, an empty list too.
      page.note(rows:)
      page.add(added) unless rows.empty?
    end

    # One use each row's signature takes, and one it refuses: nil where the
    # record of the key is due.
    def self.examples(probe, report)
      report.fetch("rows").each do |row|
        owner, parameter, name = row.values_at("owner", "parameter", "name")
        probe.accepts "x.#{name}(arg)", x: "::#{owner}", arg: "::#{parameter}", as: row.fetch("result")
        probe.refuses "x.#{name}(nil)", x: "::#{owner}", because: "Ruby::ArgumentTypeMismatch"
      end
    end

    # Lean decides each typed method's result against its operation, and
    # the return the signatures of the run wrote for it.
    def self.certify(lean, report, signatures)
      rows = report.fetch("rows").map do |row|
        written = signatures.returns(row.fetch("owner"), row.fetch("name")).to_s
        lean.tuple(lean.string(row.fetch("operation")), lean.string(row.fetch("result")), lean.string(written))
      end
      lean.decide "agrees", lean.list(rows), about: "Each predicate over any? gives bool, and each over find the reader's type, which allows nil, as written."
    end

    # A foreign-key comparison supplies a candidate parameter domain, not a
    # unique runtime class. Accept only a single lexical block and direct reads.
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

    # Each predicate of the models, and the signatures of those models.
    def self.rows(files, report)
      text = +""
      groups = Schema.model_nodes(files.select { |path, _| path.start_with?("app/") }, true)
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
      [rows, text]
    end
  end
end

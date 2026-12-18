# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"

module Sigfactory
  # A text-only skeleton cannot rule out a dynamic implementation between
  # a receiver and the ancestor whose signature the checker selected.
  class PlainShadows
    # @rbs texts: Hash[String, String]
    # @rbs hierarchy: Receivers::Hierarchy
    #: (Hash[String, String], Receivers::Hierarchy) -> void
    def initialize(texts, hierarchy)
      @names = {} #: Hash[[String, String?], String]
      @ends = {} #: Hash[[String, Integer], Integer]
      texts.each do |path, text|
        next unless text.include?("define_method") || text.include?("alias_method")

        bounded = {} #: Hash[Integer, Array[String]]
        queue = [[Prism.parse(text).value, ""]] #: Array[[Prism::Node, String]]
        queue.each do |node, outer|
          owner = outer
          case node
          when Prism::StatementsNode
            node.body.each_cons(2) { |pair| table(pair.fetch(0), pair.fetch(1), bounded) }
          when Prism::ClassNode, Prism::ModuleNode
            name = Outline.written(node.constant_path)
            owner = name && !name.start_with?("::") && !outer.empty? ? "#{outer}::#{name}" : name.to_s.delete_prefix("::")
          when Prism::CallNode
            if %i[define_method alias_method].include?(node.name) && !owner.empty? &&
               (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode))
              arg = node.arguments&.arguments&.first
              # A computed name (including a destructured alias in an
              # operator table) cannot exclude any instance selector.
              key = arg.is_a?(Prism::SymbolNode) || arg.is_a?(Prism::StringNode) ? arg.unescaped : nil
              keys = bounded[node.location.start_offset] || [key]
              receivers = Set[owner] #: Set[String]
              pending = [owner]
              pending.each do |host|
                (hierarchy.hosts.fetch(host, []) + Receivers.descendants(hierarchy, host)).each do |child|
                  pending << child if receivers.add?(child)
                end
              end
              receivers.each do |host|
                label = "#{node.name} at #{path}:#{node.location.start_line}"
                keys.each do |selector|
                  index = [host, selector] #: [String, String?]
                  @names[index] = [@names[index], label].compact.join(", ")
                end
              end
            end
          end
          node.compact_child_nodes.each { queue << [_1, owner] }
        end
      end
      return if @names.empty?

      texts.each do |path, text|
        nodes = [Prism.parse(text).value] #: Array[Prism::Node]
        nodes.each do |node|
          nodes.concat(node.compact_child_nodes)
          next unless node.is_a?(Prism::DefNode)

          key = [path, node.location.start_line] #: [String, Integer]
          @ends[key] = [@ends.fetch(key, 0), node.location.end_line].max
        end
      end
    end

    # Adjacent table and loop, with ordinary Array#each and freeze.
    # Only a directly bound, unchanged column can narrow the name set.
    # @rbs write: Prism::Node
    # @rbs loop_node: Prism::Node
    # @rbs bounded: Hash[Integer, Array[String]]
    #: (Prism::Node, Prism::Node, Hash[Integer, Array[String]]) -> void
    def table(write, loop_node, bounded)
      return unless write.is_a?(Prism::ConstantWriteNode) && loop_node.is_a?(Prism::CallNode) && loop_node.name == :each

      receiver = loop_node.receiver
      frozen = write.value
      return unless receiver.is_a?(Prism::ConstantReadNode) && receiver.name == write.name && !loop_node.arguments
      return unless frozen.is_a?(Prism::CallNode) && frozen.name == :freeze && !frozen.arguments && !frozen.block

      array = frozen.receiver
      block = loop_node.block
      return unless array.is_a?(Prism::ArrayNode) && block.is_a?(Prism::BlockNode)

      params = block.parameters
      return unless params.is_a?(Prism::BlockParametersNode) && params.locals.empty?

      arguments = params.parameters
      return unless arguments && arguments.compact_child_nodes.one?

      param = arguments.requireds.first
      body = block.body
      return unless body.is_a?(Prism::StatementsNode)

      columns = {} #: Hash[Symbol, Array[String]]
      if param.is_a?(Prism::RequiredParameterNode)
        return unless array.elements.all? { _1.is_a?(Prism::SymbolNode) }

        columns[param.name] = array.elements.filter_map { _1.unescaped if _1.is_a?(Prism::SymbolNode) }
      elsif param.is_a?(Prism::MultiTargetNode) && !param.rest && param.rights.empty?
        param.lefts.each_with_index do |item, offset|
          return unless item.is_a?(Prism::RequiredParameterNode)

          values = [] #: Array[String]
          array.elements.each do |row|
            return unless row.is_a?(Prism::ArrayNode) && row.elements.all? { _1.is_a?(Prism::SymbolNode) }

            field = row.elements[offset]
            values << field.unescaped if field.is_a?(Prism::SymbolNode)
          end
          columns[item.name] = values
        end
      end
      return if columns.empty?

      # Do not follow aliases, nested blocks, substitutions or writes.
      candidates = {} #: Hash[Integer, Array[String]]
      body.body.each do |statement|
        node = statement
        if node.is_a?(Prism::IfNode) && !node.subsequent && node.predicate.is_a?(Prism::LocalVariableReadNode)
          arm = node.statements
          return unless arm && arm.body.one?

          node = arm.body.first
        end
        if node.is_a?(Prism::LocalVariableWriteNode) && !columns.key?(node.name)
          parts = [node.value] #: Array[Prism::Node]
          parts.each do |child|
            case child
            when Prism::CallNode
              return unless %i[to_s tr to_sym].include?(child.name) && !child.block
            when Prism::LocalVariableReadNode, Prism::ArgumentsNode, Prism::StringNode
            else return
            end
            parts.concat(child.compact_child_nodes)
          end
          next
        end
        return unless node.is_a?(Prism::CallNode) && node.receiver.nil? && %i[define_method alias_method].include?(node.name)

        args = node.arguments&.arguments
        return unless args && args.all? { _1.is_a?(Prism::LocalVariableReadNode) }

        first = args.first
        return unless first.is_a?(Prism::LocalVariableReadNode) && first.depth.zero?

        values = columns[first.name]
        candidates[node.location.start_offset] = values if values && !values.empty?
      end
      bounded.merge!(candidates)
    end

    # Hold the whole def, including values written or passed on before
    # its last expression. Recompute as receiver types change each round.
    # @rbs rows: Array[Results::Result]
    # @rbs calls: Array[Parameters::Call]
    #: (Array[Results::Result], Array[Parameters::Call]) -> [Hash[[String, Integer], String], Set[[String, Integer]]]
    def affected(rows, calls)
      reasons = {} #: Hash[[String, Integer], String]
      lines = Set.new #: Set[[String, Integer]]
      return [reasons, lines] if @names.empty?

      by_file = calls.group_by(&:path)
      rows.each do |row|
        key = [row.path, row.line] #: [String, Integer]
        last = @ends[key] or next
        by_file.fetch(row.path, []).each do |call|
          next unless call.line.between?(row.line, last) && call.kind == "typed"

          targets = if call.receiver.nil? || call.receiver_type == "self"
                      [row.owner.to_s].reject { row.singleton }
                    else
                      Results.arms(call.receiver_type.to_s)
                    end
          targets.each do |target|
            host = target.delete_suffix("?").delete_prefix("::").split("[").first.to_s
            why = @names[[host, call.name]] || @names[[host, nil]]
            next unless why

            reasons[key] = "#{why} may replace #{host}##{call.name} at #{row.path}:#{call.line}, so its ancestor's result is not evidence"
            (row.line..last).each { lines << [row.path, _1] }
          end
        end
      end
      [reasons, lines]
    end
  end
end

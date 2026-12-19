# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"

module Sigfactory
  # A text-only skeleton cannot rule out a dynamic implementation between
  # a receiver and the ancestor whose signature the checker selected.
  class PlainShadows
    # @rbs @known: Set[String]
    # @rbs @assigned: Set[String]
    # @rbs @names: Hash[[String, String?], String]
    # @rbs @patterns: Hash[String, Array[[String, String, String]]]
    # @rbs @ends: Hash[[String, Integer], Integer]

    # @rbs texts: Hash[String, String]
    # @rbs hierarchy: Receivers::Hierarchy
    #: (Hash[String, String], Receivers::Hierarchy) -> void
    def initialize(texts, hierarchy)
      @known = hierarchy.parents.keys.to_set | hierarchy.modules
      @assigned = Set.new #: Set[String]
      if texts.values.any? { _1.include?("define_method") || _1.include?("alias_method") }
        texts.each_value do |source|
          next unless source.include?("=")

          nodes = [Prism.parse(source).value] #: Array[Prism::Node]
          nodes.each do |node|
            nodes.concat(node.compact_child_nodes)
            case node
            when Prism::ConstantWriteNode, Prism::ConstantOrWriteNode, Prism::ConstantTargetNode
              @assigned << node.name.to_s
            when Prism::ConstantPathWriteNode, Prism::ConstantPathOrWriteNode
              @assigned << node.target.name.to_s
            end
          end
        end
      end
      @names = {} #: Hash[[String, String?], String]
      @patterns = {} #: Hash[String, Array[[String, String, String]]]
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
            literal_selectors(node, bounded) if node.name == :each
            if %i[class_eval module_eval class_exec module_exec].include?(node.name) && node.block
              scope = target(node.receiver, outer)
              node.compact_child_nodes.each { queue << [_1, _1.equal?(node.block) ? scope : outer] }
              next
            end
            if %i[define_method alias_method].include?(node.name)
              host_name = target(node.receiver, outer)
              arg = node.arguments&.arguments&.first
              # Keep a wildcard unless a literal, table or fixed boundary
              # rules out unrelated selectors.
              key = arg.is_a?(Prism::SymbolNode) || arg.is_a?(Prism::StringNode) ? arg.unescaped : nil
              keys = bounded[node.location.start_offset] || [key]
              pattern = affixes(arg)
              receivers = Set[host_name] #: Set[String]
              pending = [host_name]
              pending.each do |host|
                (hierarchy.hosts.fetch(host, []) + Receivers.descendants(hierarchy, host)).each do |child|
                  pending << child if receivers.add?(child)
                end
              end
              # The text does not settle whether self is a host's instance
              # or the host itself (`class << self`, an extended module,
              # `singleton_class`), so the method may land on either side.
              receivers.flat_map { _1 == "*" ? [_1] : [_1, "singleton(::#{_1})"] }.each do |host|
                label = "#{node.name} at #{path}:#{node.location.start_line}"
                if pattern
                  (@patterns[host] ||= []) << [pattern[0], pattern[1], label]
                  next
                end
                keys.each do |selector|
                  index = [host, selector] #: [String, String?]
                  @names[index] = [@names.fetch(index, nil), label].compact.join(", ")
                end
              end
            end
          end
          owner = "*" if !owner.empty? && assigned?(owner)
          node.compact_child_nodes.each { queue << [_1, owner] }
        end
      end
      return if @names.empty? && @patterns.empty?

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

    # A relative constant in a nested scope may resolve outside that
    # namespace. Keep its selector for every host until lookup is known.
    # @rbs receiver: Prism::Node?
    # @rbs outer: String
    #: (Prism::Node?, String) -> String
    def target(receiver, outer)
      return outer.empty? ? "*" : outer if receiver.nil? || receiver.is_a?(Prism::SelfNode)
      # Every host is kept on both sides, so the singleton class of a
      # receiver names the same hosts as the receiver.
      if receiver.is_a?(Prism::CallNode) && receiver.name == :singleton_class && !receiver.arguments && !receiver.block
        return target(receiver.receiver, outer)
      end

      name = Outline.written(receiver)
      return "*" unless name && (outer.empty? || name.start_with?("::"))

      host = name.delete_prefix("::")
      @known.include?(host) && !assigned?(host) ? host : "*"
    end

    # @rbs name: String
    #: (String) -> bool
    def assigned?(name)
      name.split("::").any? { @assigned.include?(_1) }
    end

    # Interpolation can supply any middle, including an empty string.
    # Only an actual literal at either end constrains the selector.
    #: (Prism::Node?) -> [String, String]?
    def affixes(arg)
      return unless arg.is_a?(Prism::InterpolatedStringNode) || arg.is_a?(Prism::InterpolatedSymbolNode)

      first = arg.parts.first
      last = arg.parts.last
      prefix = first.is_a?(Prism::StringNode) ? first.unescaped : ""
      suffix = last.is_a?(Prism::StringNode) ? last.unescaped : ""
      return if prefix.empty? && suffix.empty?
      return unless prefix.ascii_only? && suffix.ascii_only?

      [prefix, suffix]
    end

    #: (String, String) -> String?
    def matching(host, name)
      exact = @names.fetch([host, name], nil) || @names.fetch([host, nil], nil)
      return exact if exact

      @patterns.fetch(host, []).each do |prefix, suffix, reason|
        return reason if name.start_with?(prefix) && name.end_with?(suffix)
      end
      nil
    end

    # The sole statement reads a fresh symbol binding before any code in
    # the loop can change it. Nested definitions still get their own scan.
    #: (Prism::CallNode, Hash[Integer, Array[String]]) -> void
    def literal_selectors(loop_node, bounded)
      return if loop_node.arguments

      array = loop_node.receiver
      if array.is_a?(Prism::CallNode) && array.name == :freeze && !array.arguments && !array.block
        array = array.receiver
      end
      return unless array.is_a?(Prism::ArrayNode) && !array.elements.empty?
      return unless array.elements.all? { _1.is_a?(Prism::SymbolNode) }

      block = loop_node.block
      return unless block.is_a?(Prism::BlockNode)

      params = block.parameters
      return unless params.is_a?(Prism::BlockParametersNode) && params.locals.empty?

      arguments = params.parameters
      return unless arguments && arguments.compact_child_nodes.one?

      param = arguments.requireds.first
      body = block.body
      return unless param.is_a?(Prism::RequiredParameterNode) && body.is_a?(Prism::StatementsNode) && body.body.one?

      call = body.body.first
      return unless call.is_a?(Prism::CallNode) && %i[define_method alias_method].include?(call.name)
      return unless call.receiver.nil? || call.receiver.is_a?(Prism::SelfNode)

      key = call.arguments&.arguments&.first
      return unless key.is_a?(Prism::LocalVariableReadNode) && key.depth.zero? && key.name == param.name

      bounded[call.location.start_offset] = array.elements.filter_map { _1.unescaped if _1.is_a?(Prism::SymbolNode) }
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
      return [reasons, lines] if @names.empty? && @patterns.empty?

      by_file = calls.group_by(&:path)
      rows.each do |row|
        key = [row.path, row.line] #: [String, Integer]
        last = @ends.fetch(key, nil) or next
        by_file.fetch(row.path, []).each do |call|
          next unless call.line.between?(row.line, last) && call.kind == "typed"

          # A class method's implicit receiver is the class itself, which
          # `singleton_class.define_method` can change as well.
          targets = if call.receiver.nil? || call.receiver_type == "self"
                      [row.singleton ? "singleton(#{row.owner})" : row.owner.to_s]
                    else
                      Results.arms(call.receiver_type.to_s)
                    end
          targets.each do |target|
            host = target.delete_suffix("?").delete_prefix("::").split("[").first.to_s
            why = matching(host, call.name) || matching("*", call.name)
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

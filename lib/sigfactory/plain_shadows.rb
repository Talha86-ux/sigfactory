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

    # The calls that change which body answers a name of their receiver,
    # under the name of their first argument.
    DEFINERS = %i[define_method alias_method define_singleton_method remove_method undef_method].freeze #: Array[Symbol]

    # The calls whose block runs with the receiver as self, or whose string
    # runs as code there.
    EVALS = %i[class_eval module_eval class_exec module_exec instance_eval instance_exec].freeze #: Array[Symbol]

    # The calls that call the method their first argument names.
    SENDS = %i[send public_send __send__].freeze #: Array[Symbol]

    # The calls that hand out a method as an object, to be called later.
    REFLECTS = %i[method instance_method public_method public_instance_method singleton_method].freeze #: Array[Symbol]

    # A text that names none of these defines nothing PlainShadows reads.
    MENTIONS = Regexp.union(*(DEFINERS + EVALS + SENDS + REFLECTS + %i[eval new]).map(&:to_s)) #: Regexp

    # @rbs texts: Hash[String, String]
    # @rbs hierarchy: Receivers::Hierarchy
    #: (Hash[String, String], Receivers::Hierarchy) -> void
    def initialize(texts, hierarchy)
      @known = hierarchy.parents.keys.to_set | hierarchy.modules
      @assigned = Set.new #: Set[String]
      if texts.values.any? { _1.match?(MENTIONS) }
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
        next unless text.match?(MENTIONS)

        bounded = {} #: Hash[Integer, Array[String]]
        tree = Prism.parse(text).value
        literal = literal_reads(tree)
        queue = [[tree, ""]] #: Array[[Prism::Node, String]]
        queue.each do |node, outer|
          owner = outer
          case node
          when Prism::StatementsNode
            node.body.each_cons(2) { |pair| table(pair.fetch(0), pair.fetch(1), bounded) }
          when Prism::ClassNode, Prism::ModuleNode
            name = Outline.written(node.constant_path)
            owner = name && !name.start_with?("::") && !outer.empty? ? "#{outer}::#{name}" : name.to_s.delete_prefix("::")
          when Prism::CallNode
            called, args = called(node)
            literal_selectors(node, bounded) if node.name == :each
            # A local that only ever holds a literal holds no module, and its
            # own methods define nothing on any class.
            receiver = node.receiver
            if receiver.is_a?(Prism::LocalVariableReadNode) && literal.include?(receiver.location.start_offset)
              node.compact_child_nodes.each { queue << [_1, outer] }
              next
            end
            # The block of Module.new or Class.new defines on a module the
            # text may mix into any class.
            if called == :new && node.block && %w[Module Class ::Module ::Class].include?(Outline.written(node.receiver).to_s)
              node.compact_child_nodes.each { queue << [_1, _1.equal?(node.block) ? "*" : outer] }
              next
            end
            # A Method or UnboundMethod of a definer can be called later on
            # any receiver, with any name.
            if REFLECTS.include?(called)
              name = args.first
              selector = name.is_a?(Prism::SymbolNode) || name.is_a?(Prism::StringNode) ? name.unescaped.to_sym : nil
              if selector.nil? || (DEFINERS + EVALS + SENDS + %i[eval]).include?(selector)
                wildcard = ["*", nil] #: [String, String?]
                @names[wildcard] = [@names.fetch(wildcard, nil), "#{called} at #{path}:#{node.location.start_line}"].compact.join(", ")
              end
            end
            if EVALS.include?(called) && node.block
              scope = target(node.receiver, outer)
              node.compact_child_nodes.each { queue << [_1, _1.equal?(node.block) ? scope : outer] }
              next
            end
            # A string that an eval runs can define any name.
            evaluated = (EVALS.include?(called) || called == :eval) && !args.empty?
            if DEFINERS.include?(called) || evaluated
              host_name = called == :eval ? "*" : target(node.receiver, outer)
              arg = evaluated ? nil : args.first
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
              # A call typed as an ancestor of a host may reach the host's
              # object, where the new body answers.
              receivers.to_a.each do |host|
                above = [host]
                above.each do |name|
                  [hierarchy.parents[name], *hierarchy.mixins.fetch(name, [])].compact.each do |parent|
                    above << parent if receivers.add?(parent)
                  end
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

    # The method a call reaches and its arguments, through send by a
    # literal name. A send by a name the text does not spell may reach
    # define_method, with a name the text does not spell either.
    # @rbs node: Prism::CallNode
    #: (Prism::CallNode) -> [Symbol, Array[Prism::Node]]
    def called(node)
      args = node.arguments&.arguments || []
      return [node.name, args] unless SENDS.include?(node.name)

      first, *rest = args
      return [first.unescaped.to_sym, rest] if first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)

      [:define_method, []]
    end

    # The literals that are never a module.
    LITERALS = [
      Prism::ArrayNode, Prism::HashNode, Prism::StringNode, Prism::InterpolatedStringNode, Prism::XStringNode,
      Prism::SymbolNode, Prism::InterpolatedSymbolNode, Prism::IntegerNode, Prism::FloatNode, Prism::RationalNode,
      Prism::ImaginaryNode, Prism::RangeNode, Prism::RegularExpressionNode, Prism::InterpolatedRegularExpressionNode,
      Prism::NilNode, Prism::TrueNode, Prism::FalseNode
    ].freeze #: Array[singleton(Prism::Node)]

    # The reads of a def's locals that only ever hold a literal: each write
    # of the local in the def is a plain `x = literal`. Any other write (a
    # parameter, a multiple, operator, or block write) holds what it may,
    # and so does every local of a def that holds a block, a lambda, a
    # block argument, binding, or eval: code that gets a block's binding
    # can write a local by name.
    # @rbs tree: Prism::Node
    #: (Prism::Node) -> Set[Integer]
    def literal_reads(tree)
      found = Set.new #: Set[Integer]
      nodes = [tree] #: Array[Prism::Node]
      nodes.each do |node|
        nodes.concat(node.compact_child_nodes)
        next unless node.is_a?(Prism::DefNode)

        held = Set.new #: Set[Symbol]
        other = Set.new #: Set[Symbol]
        reads = [] #: Array[Prism::LocalVariableReadNode]
        open = false
        again = false
        openers = [] #: Array[Integer]
        inner = [node.parameters, node.body].compact #: Array[Prism::Node]
        inner.each do |each|
          case each
          when Prism::DefNode then next
          when Prism::BlockNode, Prism::LambdaNode, Prism::BlockArgumentNode then open = true
          when Prism::CallNode then openers << each.location.start_offset if opens_locals?(each)
          when Prism::WhileNode, Prism::UntilNode, Prism::ForNode, Prism::RetryNode, Prism::RedoNode then again = true
          when Prism::LocalVariableReadNode then reads << each
          when Prism::LocalVariableWriteNode
            value = each.value
            LITERALS.any? { value.is_a?(_1) } ? held << each.name : other << each.name
          when Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode,
               Prism::LocalVariableAndWriteNode, Prism::RequiredParameterNode, Prism::OptionalParameterNode,
               Prism::RequiredKeywordParameterNode, Prism::OptionalKeywordParameterNode, Prism::BlockLocalVariableNode
            other << each.name
          when Prism::RestParameterNode, Prism::KeywordRestParameterNode, Prism::BlockParameterNode
            name = each.name
            other << name if name
          end
          inner.concat(each.compact_child_nodes)
        end
        # A call that may rewrite the locals does so only once it runs, so a
        # read before it (its own receiver included) still holds the literal,
        # unless a loop or a retry can run that read again after the call.
        next if open || (again && !openers.empty?)

        last = openers.min
        only = held - other
        reads.each { found << _1.location.start_offset if only.include?(_1.name) && (last.nil? || _1.location.start_offset <= last) }
      end
      found
    end

    # A call that can reach the def's binding, or one whose name the text does
    # not give (so it may be such a call), can rewrite any of its locals.
    OPENERS = %i[binding eval local_variable_set] + EVALS #: Array[Symbol]
    
    #: (Prism::CallNode) -> bool
    def opens_locals?(call)
      return true if OPENERS.include?(call.name)
      return false unless (SENDS + REFLECTS).include?(call.name)
    
      name = call.arguments&.arguments&.first
      return true unless name.is_a?(Prism::SymbolNode) || name.is_a?(Prism::StringNode)
    
      OPENERS.include?(name.unescaped.to_sym) || SENDS.include?(name.unescaped.to_sym)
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

# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"

module Sigfactory
  # A container type at construction is not evidence for its contents
  # after mutation. Keep aliases of local and memoized literals together.
  class CollectionFlow
    # @rbs @literal: Set[Prism::Node]
    # @rbs @keys: Set[[String, Integer, String, String]]
    # @rbs @hashes: Set[[String, Integer, String, Integer]]

    MUTATORS = %i[push << append prepend unshift insert concat replace []= fill map! collect! flatten!
                  store merge! update transform_values! transform_keys!].freeze #: Array[Symbol]

    # A send by a literal name is the call it names; one by any other name
    # may be any mutator, so it changes its receiver too.
    SENDS = %i[send public_send __send__].freeze #: Array[Symbol]

    attr_reader :defs #: Set[[String, Integer]]
    attr_reader :lines #: Set[[String, Integer]]

    # @rbs code: Assigned::Code
    #: (Assigned::Code) -> void
    def initialize(code)
      @defs = Set.new
      @lines = Set.new
      @literal = Set.new #: Set[Prism::Node]
      @keys = Set.new #: Set[[String, Integer, String, String]]
      @hashes = Set.new #: Set[[String, Integer, String, Integer]]
      (code.classes.values + code.modules.values).each { scan(_1.defs.values) }
    end

    # @rbs methods: Array[Assigned::Def]
    #: (Array[Assigned::Def]) -> void
    def scan(methods)
      edges = [] #: Array[[String, String]]
      arrays = Set.new #: Set[String]
      changed = Set.new #: Set[String]
      uses = {} #: Hash[Assigned::Def, Set[String]]
      params = methods.to_h { [_1.node.name, _1.node.parameters] }
      methods.each do |entry|
        fn = entry.node
        nodes = [fn] #: Array[Prism::Node]
        nodes.each { nodes.concat(_1.compact_child_nodes) }
        literals(fn)
        hashes(entry.path, nodes)
        reads = Set.new #: Set[String]
        uses[entry] = reads
        nodes.each do |node|
          ref = reference(fn.name, node)
          reads << ref if ref
          case node
          when Prism::LocalVariableWriteNode, Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode
            to = node.is_a?(Prism::LocalVariableWriteNode) ? "#{fn.name}:#{node.name}" : node.name.to_s
            reads << to
            edges << [to, to.delete_prefix("@")] if to.start_with?("@")
            arrays << to if container?(node.value)
            from = reference(fn.name, node.value)
            edges << [to, from] if from
          when Prism::ArrayNode, Prism::HashNode, Prism::KeywordHashNode, Prism::YieldNode, Prism::SuperNode, Prism::SplatNode
            # A collection held in another collection, or handed to a block
            # or a super method, changes where the checker does not follow it.
            node.compact_child_nodes.each do |part|
              part = part.value if part.is_a?(Prism::AssocNode)
              part = part.arguments.first if part.is_a?(Prism::ArgumentsNode) && part.arguments.one?
              ref = reference(fn.name, part)
              changed << ref if ref
              part.compact_child_nodes.each { (inner = reference(fn.name, _1)) && changed << inner } if part.is_a?(Prism::ArgumentsNode)
            end
          when Prism::CallNode
            formals = params[node.name]
            bound = Set.new #: Set[Prism::Node]
            if formals && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode))
              bindings(node, formals).each do |target, actual|
                bound << actual
                source = reference(fn.name, actual)
                edges << [source, target] if source
                if container?(actual)
                  arrays << target
                  reads << target
                end
              end
            end
            node.arguments&.arguments&.each do |arg|
              escaped = [arg] #: Array[Prism::Node]
              escaped.each do |part|
                if part.is_a?(Prism::KeywordHashNode) || part.is_a?(Prism::AssocNode) ||
                   part.is_a?(Prism::SplatNode) || part.is_a?(Prism::AssocSplatNode)
                  escaped.concat(part.compact_child_nodes)
                elsif !bound.include?(part)
                  ref = reference(fn.name, part)
                  changed << ref if ref
                end
              end
            end
            receiver = reference(fn.name, node.receiver)
            # A block of a call on a collection may be handed the collection
            # or an element of it, which a write in the block changes.
            if receiver && node.block.is_a?(Prism::BlockNode)
              block_names(node.block).each { edges << [receiver, "#{fn.name}:#{_1}"] }
            end
            receiver = reference(fn.name, node.receiver)
            if receiver && %i[tap then yield_self].include?(node.name) && node.block
              alias_name = yielded(node.block)
              if alias_name
                edges << [receiver, "#{fn.name}:#{alias_name}"]
              else
                changed << receiver
              end
            end
            changed << receiver if receiver && (MUTATORS.include?(node.name) || mutating_send?(node))
          end
        end
        body = fn.body
        if body.is_a?(Prism::StatementsNode)
          last = body.body.last
          result = reference(fn.name, last)
          edges << [fn.name.to_s, result] if result
        end
      end
      return if changed.empty? || arrays.empty?

      [arrays, changed].each do |set|
        loop do
          size = set.size
          edges.each do |a, b|
            set << a << b if set.include?(a) || set.include?(b)
          end
          break if set.size == size
        end
      end
      unsafe = arrays & changed
      uses.each do |entry, reads|
        next if reads.disjoint?(unsafe)

        loc = entry.node.location
        body = entry.node.body
        last = body.body.last if body.is_a?(Prism::StatementsNode)
        independent = last && %i[integer_node float_node string_node symbol_node true_node false_node nil_node].include?(last.type) &&
                      !entry.node.breadth_first_search { _1.is_a?(Prism::ReturnNode) }
        @defs << [entry.path, loc.start_line] unless independent
        (loc.start_line..loc.end_line).each { @lines << [entry.path, _1] }
      end
    end

    # A hash literal is typed by its elements as an array literal is. An
    # empty one is `::Hash[untyped, untyped]` to the checker, which no
    # later write can make wrong.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> bool
    def container?(node)
      node.is_a?(Prism::ArrayNode) || (node.is_a?(Prism::HashNode) && !node.elements.empty?)
    end

    # Every name a block's parameters bind.
    # @rbs block: Prism::BlockNode
    #: (Prism::BlockNode) -> Array[Symbol]
    def block_names(block)
      params = block.parameters
      return %i[_1 _2 _3 _4 _5 _6 _7 _8 _9] if params.is_a?(Prism::NumberedParametersNode)
      return [:it] if params.is_a?(Prism::ItParametersNode)
      return [] unless params.is_a?(Prism::BlockParametersNode)

      names = [] #: Array[Symbol]
      nodes = [params] #: Array[Prism::Node]
      nodes.each do |node|
        nodes.concat(node.compact_child_nodes)
        case node
        when Prism::RequiredParameterNode, Prism::OptionalParameterNode, Prism::RequiredKeywordParameterNode,
             Prism::OptionalKeywordParameterNode, Prism::BlockLocalVariableNode
          names << node.name
        when Prism::RestParameterNode, Prism::KeywordRestParameterNode, Prism::BlockParameterNode
          (name = node.name) && names << name
        end
      end
      names
    end

    # @rbs call: Prism::CallNode
    #: (Prism::CallNode) -> bool
    def mutating_send?(call)
      return false unless SENDS.include?(call.name)

      name = call.arguments&.arguments&.first
      return true unless name.is_a?(Prism::SymbolNode) || name.is_a?(Prism::StringNode)

      MUTATORS.include?(name.unescaped.to_sym)
    end

    # @rbs block: Prism::Node
    #: (Prism::Node) -> Symbol?
    def yielded(block)
      return unless block.is_a?(Prism::BlockNode)

      params = block.parameters
      return :_1 if params.is_a?(Prism::NumberedParametersNode)
      return unless params.is_a?(Prism::BlockParametersNode)

      args = params.parameters
      return unless args && args.compact_child_nodes.one?

      arg = args.requireds.first
      arg.name if arg.is_a?(Prism::RequiredParameterNode)
    end

    # @rbs call: Prism::CallNode
    # @rbs params: Prism::ParametersNode
    #: (Prism::CallNode, Prism::ParametersNode) -> Array[[String, Prism::Node]]
    def bindings(call, params)
      pairs = [] #: Array[[String, Prism::Node]]
      call.arguments&.arguments&.each_with_index do |actual, i|
        if actual.is_a?(Prism::KeywordHashNode)
          actual.elements.each do |pair|
            next unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)

            key = pair.key.unescaped
            pairs << ["#{call.name}:#{key}", pair.value] if params.keywords.any? { _1.name.to_s == key }
          end
        else
          formal = params.requireds[i]
          pairs << ["#{call.name}:#{formal.name}", actual] if formal.is_a?(Prism::RequiredParameterNode)
        end
      end
      pairs
    end

    # @rbs method: Symbol
    # @rbs node: Prism::Node?
    #: (Symbol, Prism::Node?) -> String?
    def reference(method, node)
      case node
      when Prism::LocalVariableReadNode then "#{method}:#{node.name}"
      when Prism::InstanceVariableReadNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableWriteNode then node.name.to_s
      when Prism::CallNode
        # A send can return its receiver even through an unknown wrapper.
        # Follow that possible alias until a disjoint result is proved.
        if node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
          node.name.to_s
        else
          reference(method, node.receiver)
        end
      end
    end

    # Only a prefix of distinct assignments to fresh locals, before any
    # branch or call. A hash with any other value is still uncertain.
    # @rbs fn: Prism::DefNode
    #: (Prism::DefNode) -> void
    def literals(fn)
      body = fn.body
      return unless body.is_a?(Prism::StatementsNode) && !fn.parameters

      names = Set.new #: Set[Symbol]
      body.body.each do |step|
        return unless step.is_a?(Prism::LocalVariableWriteNode) && !names.include?(step.name)

        value = step.value
        if value.is_a?(Prism::HashNode)
          call = body.body.last
          return unless body.body[-2].equal?(step) && call.is_a?(Prism::CallNode) && !call.receiver && !call.block

          args = call.arguments
          return unless args && args.arguments.one?

          actual = args.arguments.first
          return unless actual.is_a?(Prism::LocalVariableReadNode) && actual.name == step.name
          known = value.elements.all? do |pair|
            pair.is_a?(Prism::AssocNode) && %i[symbol_node string_node].include?(pair.key.type) &&
              (scalar?(pair.value) || (pair.value.is_a?(Prism::LocalVariableReadNode) && names.include?(pair.value.name)))
          end
          @literal << value if known
          return
        end
        return unless scalar?(value)

        names << step.name
      end
    end

    # @rbs node: Prism::Node
    #: (Prism::Node) -> bool
    def scalar?(node)
      %i[integer_node float_node symbol_node string_node true_node false_node nil_node].include?(node.type)
    end

    # An untyped value can disappear from the inferred union of a hash.
    # Preserve unrelated arguments and independently typed scalar literals.
    # @rbs path: String
    # @rbs nodes: Array[Prism::Node]
    #: (String, Array[Prism::Node]) -> void
    def hashes(path, nodes)
      sources = Set.new #: Set[Symbol]
      locals = nodes.filter_map { _1 if _1.is_a?(Prism::LocalVariableWriteNode) }
      loop do
        size = sources.size
        locals.each { sources << _1.name if uncertain?(_1.value, sources) }
        break if size == sources.size
      end
      nodes.each do |node|
        next unless node.is_a?(Prism::CallNode)

        node.arguments&.arguments&.each_with_index do |arg, index|
          if arg.is_a?(Prism::KeywordHashNode)
            arg.elements.each do |pair|
              next unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)

              @keys << [path, node.location.start_line, node.name.to_s, pair.key.unescaped] if uncertain?(pair.value, sources)
            end
          end
          @hashes << [path, node.location.start_line, node.name.to_s, index] if uncertain?(arg, sources)
        end
      end
    end

    # @rbs node: Prism::Node
    # @rbs sources: Set[Symbol]
    #: (Prism::Node, Set[Symbol]) -> bool
    def uncertain?(node, sources)
      case node
      when Prism::LocalVariableReadNode then sources.include?(node.name)
      when Prism::HashNode
        !@literal.include?(node) && node.elements.any? do |pair|
          !pair.is_a?(Prism::AssocNode) || !%i[symbol_node string_node].include?(pair.key.type) ||
            !scalar?(pair.value)
        end
      else false
      end
    end

    # @rbs call: Parameters::Call
    #: (Parameters::Call) -> Parameters::Call
    def arguments(call)
      return call if @hashes.empty? && @keys.empty?

      args = call.arguments.each_with_index.map do |pair, i|
        if @hashes.include?([call.path, call.line, call.name, i])
          [pair[0], "untyped"] #: [String, String]
        else
          pair
        end
      end
      keywords = call.keywords.dup
      call.keywords.each_key do |key|
        keywords[key] = "untyped" if @keys.include?([call.path, call.line, call.name, key])
      end
      call.with(arguments: args, keywords: keywords)
    end
  end
end

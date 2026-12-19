# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"

module Sigfactory
  # The defs whose body may not be the method a call reaches, because the
  # checked texts define the same name on the same owner another way:
  # another def, define_method, an attribute macro, an alias, or a removal.
  # Ruby keeps the definition that runs last, and the checker types every
  # def body as if it were the one. Pure: texts in, places of defs out. It
  # reads only what the texts write; it knows no load order, so another
  # file's definition always counts.
  module Redefined
    # Calls that define the names their arguments give.
    DEFINERS = %i[define_method attr_reader attr_writer attr_accessor attr alias_method remove_method undef_method].freeze #: Array[Symbol]
    # Calls that run their first argument as a method name on the receiver.
    SENDS = %i[send public_send __send__].freeze #: Array[Symbol]
    # Calls whose block runs with the receiver as self, as a class body.
    BODIES = %i[class_eval module_eval class_exec module_exec].freeze #: Array[Symbol]
    # Calls that yield each element of a literal table to their block.
    EACH = %i[each each_with_index].freeze #: Array[Symbol]

    # One definition of a name. owners lists the names it may be on (a
    # relative constant may resolve in any enclosing namespace), or nil for
    # any owner; singleton is nil for either side; names lists the names
    # it may define, or nil for any. settled says that it runs in a class
    # body as the text loads, so its order in the file counts.
    # @rbs path: String
    # @rbs offset: Integer
    # @rbs line: Integer
    # @rbs owners: Array[String]?
    # @rbs singleton: bool?
    # @rbs names: Array[String | Regexp]?
    # @rbs label: String
    # @rbs settled: bool
    # @rbs def: bool
    Definition = Data.define(:path, :offset, :line, :owners, :singleton, :names, :label, :settled, :def)

    # Where a node sits: the namespaces around it, innermost last, the
    # side, whether it runs as the text loads, and the strings a block
    # parameter can hold where a literal table settles them.
    # @rbs nesting: Array[String]
    # @rbs singleton: bool
    # @rbs settled: bool
    # @rbs bound: Hash[Symbol, Array[String]]
    Scope = Data.define(:nesting, :singleton, :settled, :bound)

    # The place of each def ("path", line) that another definition may
    # replace, with the reason.
    # @rbs texts: Hash[String, String]
    #: (Hash[String, String]) -> Hash[[String, Integer], String]
    def self.places(texts)
      trees = [] #: Array[[String, Prism::Node]]
      texts.each do |path, text|
        result = Prism.parse(text)
        trees << [path, result.value] if result.success?
      end
      tables = tables(trees.map(&:last))
      found = [] #: Array[Definition]
      trees.each { |path, tree| Walk.new(path, tables, found).visit(tree, Scope.new(nesting: [], singleton: false, settled: true, bound: {})) }
      reasons = {} #: Hash[[String, Integer], String]
      found.select(&:def).each do |mine|
        other = found.find { |each| !each.equal?(mine) && same?(mine, each) && !before?(each, mine) }
        next unless other

        why = other.def ? "a def at #{other.path}:#{other.line} defines it again" : "#{other.label} at #{other.path}:#{other.line} may replace it"
        reasons[[mine.path, mine.line]] ||= why
      end
      reasons
    end

    # The constants written once in all the texts, each to a frozen
    # literal array, by name. A constant written twice, anywhere,
    # settles nothing.
    # @rbs trees: Array[Prism::Node]
    #: (Array[Prism::Node]) -> Hash[Symbol, Prism::ArrayNode]
    def self.tables(trees)
      writes = {} #: Hash[Symbol, Array[Prism::Node]]
      trees.each do |tree|
        nodes = [tree] #: Array[Prism::Node]
        nodes.each do |node|
          nodes.concat(node.compact_child_nodes)
          case node
          when Prism::ConstantWriteNode, Prism::ConstantOrWriteNode, Prism::ConstantOperatorWriteNode
            (writes[node.name] ||= []) << node.value
          when Prism::ConstantPathWriteNode, Prism::ConstantPathOrWriteNode, Prism::ConstantPathOperatorWriteNode
            name = node.target.name
            (writes[name] ||= []) << node.value if name
          when Prism::ConstantTargetNode
            (writes[node.name] ||= []) << node
          end
        end
      end
      found = {} #: Hash[Symbol, Prism::ArrayNode]
      writes.each do |name, values|
        next unless values.one?

        # Only a frozen table: code anywhere may add a row to another.
        value = values.first
        next unless value.is_a?(Prism::CallNode) && value.name == :freeze && !value.arguments && !value.block

        table = value.receiver
        found[name] = table if table.is_a?(Prism::ArrayNode)
      end
      found
    end

    # @rbs mine: Definition
    # @rbs other: Definition
    #: (Definition, Definition) -> bool
    def self.same?(mine, other)
      return false unless other.singleton.nil? || mine.singleton == other.singleton

      names = other.names
      if names
        name = mine.names&.first
        return false unless name.is_a?(String)
        return false unless names.any? { |each| each.is_a?(Regexp) ? each.match?(name) : each == name }
      end
      owners = other.owners or return true
      (mine.owners || []).any? { owners.include?(_1) }
    end

    # An earlier definition in the same file that runs as the file loads
    # is replaced by the def, so the def stays the one Ruby keeps.
    # @rbs other: Definition
    # @rbs mine: Definition
    #: (Definition, Definition) -> bool
    def self.before?(other, mine)
      other.path == mine.path && other.settled && mine.settled && other.offset < mine.offset
    end

    # The namespace around a node, or nil (any) where the text does not
    # say which: a class body whose name is not a constant.
    # @rbs nesting: Array[String]
    #: (Array[String]) -> Array[String]?
    def self.here(nesting)
      return ["Object"] if nesting.empty?
      last = nesting.fetch(-1)

      last.include?("?") ? nil : [last]
    end

    # One walk of one text.
    class Walk
      # @rbs @path: String
      # @rbs @tables: Hash[Symbol, Prism::ArrayNode]
      # @rbs @found: Array[Definition]

      # @rbs path: String
      # @rbs tables: Hash[Symbol, Prism::ArrayNode]
      # @rbs found: Array[Definition]
      #: (String, Hash[Symbol, Prism::ArrayNode], Array[Definition]) -> void
      def initialize(path, tables, found)
        @path = path
        @tables = tables
        @found = found
      end

      # @rbs node: Prism::Node
      # @rbs scope: Scope
      #: (Prism::Node, Scope) -> void
      def visit(node, scope)
        nesting = scope.nesting
        case node
        when Prism::ClassNode, Prism::ModuleNode
          name = Outline.written(node.constant_path)
          inner = if name.nil? then nesting + ["?"]
                  elsif name.start_with?("::") then [name.delete_prefix("::")]
                  else nesting + [nesting.empty? ? name : "#{nesting.last}::#{name}"]
                  end
          node.compact_child_nodes.each { visit(_1, scope.with(nesting: inner, singleton: false)) }
          return
        when Prism::SingletonClassNode
          body = node.body
          if node.expression.is_a?(Prism::SelfNode)
            visit(body, scope.with(singleton: true)) if body
          else
            node.compact_child_nodes.each { visit(_1, scope.with(nesting: nesting + ["?"], singleton: true, settled: false)) }
          end
          return
        when Prism::DefNode
          receiver = node.receiver
          on_self = receiver.nil? || receiver.is_a?(Prism::SelfNode)
          @found << Definition.new(path: @path, offset: node.location.start_offset, line: node.location.start_line,
                                   owners: on_self ? Redefined.here(nesting) : nil, singleton: receiver.nil? ? scope.singleton : on_self,
                                   names: [node.name.to_s], label: "def", settled: scope.settled, def: true)
          body = node.body
          visit(body, scope.with(singleton: false, settled: false, bound: {})) if body
          return
        when Prism::AliasMethodNode
          add(node, scope, Redefined.here(nesting), scope.singleton, names(node.new_name, scope), "alias")
        when Prism::UndefNode
          node.names.each { add(node, scope, Redefined.here(nesting), scope.singleton, names(_1, scope), "undef") }
        when Prism::CallNode
          call(node, scope)
          receiver = node.receiver
          arguments = node.arguments
          block = node.block
          if Redefined::BODIES.include?(node.name) && block
            visit(receiver, scope) if receiver
            visit(arguments, scope) if arguments
            owners = owners_of(receiver, nesting)
            inner = owners&.one? ? nesting + owners : nesting + ["?"]
            visit(block, scope.with(nesting: inner, singleton: false, settled: false))
            return
          end
          table = table_of(receiver) if Redefined::EACH.include?(node.name)
          if table && block.is_a?(Prism::BlockNode)
            visit(receiver, scope) if receiver
            visit(arguments, scope) if arguments
            visit(block, scope.with(settled: false, bound: scope.bound.merge(bind(block, table))))
            return
          end
        when Prism::BlockNode, Prism::LambdaNode
          node.compact_child_nodes.each { visit(_1, scope.with(settled: false)) }
          return
        end
        node.compact_child_nodes.each { visit(_1, scope) }
      end

      private

      # @rbs node: Prism::CallNode
      # @rbs scope: Scope
      #: (Prism::CallNode, Scope) -> void
      def call(node, scope)
        name = node.name
        arguments = node.arguments&.arguments || []
        receiver = node.receiver
        side = scope.singleton #: bool?
        if Redefined::SENDS.include?(name)
          sent = names(arguments.first, scope)
          definers = (Redefined::DEFINERS + [:define_singleton_method]).map(&:to_s)
          return if sent && sent.none? { |each| each.is_a?(Regexp) ? definers.any? { each.match?(_1) } : definers.include?(each) }

          method = sent&.one? ? sent.first : nil
          unless method.is_a?(String)
            # A name the text does not settle may call any of the definers.
            add(node, scope, owners_of(receiver, scope.nesting), nil, nil, "#{name} of a computed name")
            return
          end
          name = method.to_sym
          arguments = arguments.drop(1)
        end
        if name == :define_singleton_method
          side = true
        elsif !Redefined::DEFINERS.include?(name)
          return
        end
        if receiver.is_a?(Prism::CallNode) && receiver.name == :singleton_class && (receiver.receiver.nil? || receiver.receiver.is_a?(Prism::SelfNode))
          owners = Redefined.here(scope.nesting)
          side = true
        else
          owners = owners_of(receiver, scope.nesting)
        end
        given = %i[alias_method define_method define_singleton_method].include?(name) ? arguments.first(1) : arguments
        given.each do |argument|
          written = names(argument, scope)
          if written && name == :attr_accessor
            written = written.flat_map { |each| each.is_a?(String) ? [each, "#{each}="] : [each, /#{each.source}=/] }
          elsif written && name == :attr_writer
            written = written.map { |each| each.is_a?(String) ? "#{each}=" : /#{each.source}=/ }
          end
          add(node, scope, owners, side, written, name.to_s)
        end
      end

      # The names a node can give as a method name: the strings of a
      # literal, of a table's column bound to a block parameter, or a
      # pattern of an interpolation's literal parts; nil for any.
      # @rbs node: Prism::Node?
      # @rbs scope: Scope
      #: (Prism::Node?, Scope) -> Array[String | Regexp]?
      def names(node, scope)
        case node
        when Prism::SymbolNode, Prism::StringNode then [node.unescaped]
        when Prism::LocalVariableReadNode then scope.bound[node.name]
        when Prism::InterpolatedSymbolNode, Prism::InterpolatedStringNode
          pieces = node.parts.map do |part|
            case part
            when Prism::StringNode then Regexp.escape(part.unescaped)
            when Prism::EmbeddedStatementsNode
              inner = part.statements&.body || []
              strings = inner.one? ? names(inner.first, scope) : nil
              strings&.all?(String) ? "(?:#{strings.map { Regexp.escape(_1.to_s) }.join("|")})" : ".*"
            else ".*"
            end
          end
          # Anchored at both ends, unlike the =~ of a bare pattern.
          [Regexp.new("\\A#{pieces.join}\\z")]
        end
      end

      # The literal table a receiver holds: a literal array, or a constant
      # written once to one.
      # @rbs receiver: Prism::Node?
      #: (Prism::Node?) -> Prism::ArrayNode?
      def table_of(receiver)
        case receiver
        when Prism::ArrayNode then receiver
        when Prism::ConstantReadNode then @tables[receiver.name]
        when Prism::CallNode
          receiver.name == :freeze && !receiver.arguments ? table_of(receiver.receiver) : nil
        end
      end

      # What the block's parameters can hold, for each element of the
      # table that is a literal or an array of literals. A parameter whose
      # column holds anything else holds any name.
      # @rbs block: Prism::BlockNode
      # @rbs table: Prism::ArrayNode
      #: (Prism::BlockNode, Prism::ArrayNode) -> Hash[Symbol, Array[String]]
      def bind(block, table)
        params = block.parameters
        params = params.parameters if params.is_a?(Prism::BlockParametersNode)
        return {} unless params.is_a?(Prism::ParametersNode) && params.optionals.empty? && !params.rest && params.posts.empty?

        first = params.requireds.first
        literal = ->(node) { node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode) ? node.unescaped : nil } #: ^(Prism::Node?) -> String?
        bound = {} #: Hash[Symbol, Array[String]]
        case first
        when Prism::RequiredParameterNode
          strings = table.elements.map { literal.(_1) }
          bound[first.name] = strings.compact if strings.all?
        when Prism::MultiTargetNode
          rows = table.elements
          return bound unless first.rest.nil? && first.rights.empty? && rows.all? { _1.is_a?(Prism::ArrayNode) }

          first.lefts.each_with_index do |target, index|
            next unless target.is_a?(Prism::RequiredParameterNode)

            cells = rows.map { |row| row.is_a?(Prism::ArrayNode) ? row.elements[index] : nil }
            # A short row gives nil, which names no method.
            strings = cells.compact.map { literal.(_1) }
            bound[target.name] = strings.compact if strings.all?
          end
        end
        # A parameter the block writes again holds whatever it is given.
        nodes = [block] #: Array[Prism::Node]
        nodes.each do |node|
          nodes.concat(node.compact_child_nodes)
          case node
          when Prism::LocalVariableWriteNode, Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode,
               Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode
            bound.delete(node.name)
          end
        end
        bound
      end

      # @rbs receiver: Prism::Node?
      # @rbs nesting: Array[String]
      #: (Prism::Node?, Array[String]) -> Array[String]?
      def owners_of(receiver, nesting)
        return Redefined.here(nesting) if receiver.nil? || receiver.is_a?(Prism::SelfNode)

        name = Outline.written(receiver) or return nil
        return [name.delete_prefix("::")] if name.start_with?("::")

        ([""] + nesting.reject { _1.include?("?") }).map { _1.empty? ? name : "#{_1}::#{name}" }
      end

      # @rbs node: Prism::Node
      # @rbs scope: Scope
      # @rbs owners: Array[String]?
      # @rbs singleton: bool?
      # @rbs names: Array[String | Regexp]?
      # @rbs label: String
      #: (Prism::Node, Scope, Array[String]?, bool?, Array[String | Regexp]?, String) -> void
      def add(node, scope, owners, singleton, names, label)
        @found << Definition.new(path: @path, offset: node.location.start_offset, line: node.location.start_line, owners:, singleton:,
                                 names:, label:, settled: scope.settled, def: false)
      end
    end
  end
end

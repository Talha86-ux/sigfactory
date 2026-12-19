# frozen_string_literal: true
# rbs_inline: enabled

require "prism"

module Sigfactory
  # Whether the body of a named scope is shown to give a relation. Rails
  # runs the body on the model's relation and returns what it gives, or
  # the relation where it gives nil or false, so `scope :seven, -> { 7 }`
  # makes `Item.seven` return 7. A scope is the model's relation only
  # where the text shows that every value its body can end with is nil,
  # false, or a relation: a query method of Active Record on self, or
  # another scope of the model, which the caller settles.
  #
  # Knows Prism and nothing of Rails, files, or Steep: a text and the
  # line the body's block starts on in, a reason or the scopes it leans
  # on out.
  module ScopeBodies
    # The methods of a relation that give a new relation whatever they are
    # given, as Active Record's QueryMethods and SpawnMethods spawn one. A
    # method that also takes a block gives something else with it, as
    # select does, so a call with a block is not read. group and regroup
    # are left out: the signature of the model's relation takes it as one
    # that nothing groups, as its minimum and maximum give one value where
    # a grouped relation gives a Hash. merge is read apart (merged),
    # and extending is left out, since what it is given may replace the
    # relation's methods.
    RELATION = %w[
      all annotate create_with distinct eager_load except excluding from having in_order_of includes joins
      left_joins left_outer_joins limit lock none offset only optimizer_hints or order preload readonly references
      reorder reverse_order rewhere select strict_loading unscope unscoped where without
    ].freeze #: Array[String]

    # The query methods left out of RELATION, which a scope of the model
    # cannot be named either.
    UNREAD = %w[group regroup merge extending].freeze #: Array[String]

    # The methods of `where` with no argument (its chain) that give a relation.
    CHAIN = %w[not missing associated].freeze #: Array[String]

    # What the body says: the scopes of the model it leans on, or why it
    # is not shown to give a relation.
    Reading = Data.define(
      :scopes, #: Array[String]
      :reason #: String?
    )

    # The calls whose block argument a body is read from: the second
    # argument of `scope :name`, of an association's macro, where Rails
    # runs it on the target's relation as it runs a scope, and the first
    # argument or the block of `default_scope`.
    KINDS = {
      scope: %i[scope],
      association: %i[has_many has_one belongs_to has_and_belongs_to_many],
      default_scope: %i[default_scope]
    }.freeze #: Hash[Symbol, Array[Symbol]]

    # Reads the body whose block starts on line, written as a lambda or a
    # block of `lambda` or `proc`, or as the block of `default_scope`, in
    # the call of its kind for the name (KINDS). Only one block may start
    # on that line, since Ruby gives a block's line and not its column.
    # @rbs text: String
    # @rbs line: Integer
    # @rbs name: String
    # @rbs kind: Symbol
    #: (String, Integer, String, ?Symbol) -> Reading
    def self.read(text, line, name, kind = :scope)
      root = Prism.parse(text).value
      blocks = [] #: Array[Prism::Node]
      calls = [] #: Array[Prism::CallNode]
      gather(root, blocks, calls)
      starting = blocks.select { _1.location.start_line == line }
      return refused("#{starting.size} blocks start on line #{line}, and Ruby says only the line of the scope's") unless starting.size == 1

      body = starting.fetch(0)
      written = kind == :default_scope ? "default_scope" : "#{kind == :scope ? "scope" : "an association"} :#{name}"
      return refused("the block on line #{line} is not written as the body of `#{written}`") unless calls.any? { body_of?(_1, body, name, kind) }

      statements = body.is_a?(Prism::LambdaNode) ? body.body : body.then { _1.is_a?(Prism::BlockNode) ? _1.body : nil }
      exits = [] #: Array[Prism::NextNode]
      leaving = leaves(statements, exits)
      return refused("its body leaves with `#{leaving.slice}`, whose value sigfactory does not follow") if leaving

      scopes = [] #: Array[String]
      Thread.current[LOCALS] = settled_locals(statements)
      reason = exits.lazy.filter_map { next_value(_1, scopes) }.first || value(statements, scopes)
      Reading.new(scopes: scopes.uniq, reason: reason)
    ensure
      Thread.current[LOCALS] = nil
    end

    # Where the reading keeps the locals of the body it reads, by name:
    # the value of the one write of each, nil for one written otherwise.
    LOCALS = :sigfactory_scope_locals

    # Each local the body writes, with the value of its one plain write
    # outside any block, lambda, or loop, else nil: a local written more
    # than once, or in a way that is not a plain write, is not followed.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> Hash[Symbol, Prism::Node?]
    def self.settled_locals(node)
      found = {} #: Hash[Symbol, Prism::Node?]
      collect_locals(node, false, found) if node
      found
    end

    # @rbs child: Prism::Node
    # @rbs nested: bool
    # @rbs found: Hash[Symbol, Prism::Node?]
    #: (Prism::Node, bool, Hash[Symbol, Prism::Node?]) -> void
    def self.collect_locals(child, nested, found)
      case child
      when Prism::LocalVariableWriteNode
        found[child.name] = found.key?(child.name) || nested ? nil : child.value
      when Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode, Prism::LocalVariableTargetNode
        found[child.name] = nil
      end
      inner = nested || [Prism::BlockNode, Prism::LambdaNode, Prism::WhileNode, Prism::UntilNode, Prism::ForNode].any? { child.is_a?(_1) }
      child.compact_child_nodes.each { collect_locals(_1, inner, found) }
    end

    # Why the value of a next that leaves the body is not shown, nil when
    # it is.
    # @rbs node: Prism::NextNode
    # @rbs scopes: Array[String]
    #: (Prism::NextNode, Array[String]) -> String?
    def self.next_value(node, scopes)
      given = node.arguments&.arguments || []
      return "its body leaves with `#{node.slice}`, which gives an array" if given.size > 1

      value(given.first, scopes)
    end

    # @rbs reason: String
    #: (String) -> Reading
    def self.refused(reason) = Reading.new(scopes: [], reason: reason)

    # The lines a text starts the body of `scope :name` on, in a body of
    # the class named, as its nesting spells it.
    # @rbs text: String
    # @rbs class_name: String
    # @rbs name: String
    #: (String, String, String) -> Array[Integer]
    def self.places(text, class_name, name)
      lines = [] #: Array[Integer]
      queue = [[Prism.parse(text).value, nil]] #: Array[[Prism::Node, String?]]
      while (entry = queue.pop)
        node, owner = entry
        if node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)
          written = node.constant_path.slice
          owner = written.start_with?("::") || owner.nil? ? written.delete_prefix("::") : "#{owner}::#{written}"
        elsif node.is_a?(Prism::CallNode) && owner == class_name
          body = node.arguments&.arguments&.[](1)
          body = body.block if body.is_a?(Prism::CallNode) && %i[lambda proc].include?(body.name)
          first = node.arguments&.arguments&.first
          literal = (first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)) && first.unescaped == name
          lines << body.location.start_line if body && literal && body_of?(node, body, name, :scope)
        end
        node.compact_child_nodes.each { queue << [_1, owner] }
      end
      lines
    end

    # Every lambda, every block of a `lambda`, `proc`, or `default_scope`
    # call, and every call.
    # @rbs node: Prism::Node
    # @rbs blocks: Array[Prism::Node]
    # @rbs calls: Array[Prism::CallNode]
    #: (Prism::Node, Array[Prism::Node], Array[Prism::CallNode]) -> void
    def self.gather(node, blocks, calls)
      blocks << node if node.is_a?(Prism::LambdaNode)
      if node.is_a?(Prism::CallNode)
        blocks << node.block if node.receiver.nil? && %i[lambda proc default_scope].include?(node.name) && node.block.is_a?(Prism::BlockNode)
        calls << node
      end
      node.compact_child_nodes.each { gather(_1, blocks, calls) }
    end

    # Whether the body is what the call on self of the kind runs: its
    # block argument, for a scope or an association after the name.
    # @rbs call: Prism::CallNode
    # @rbs body: Prism::Node
    # @rbs name: String
    # @rbs kind: Symbol
    #: (Prism::CallNode, Prism::Node, String, Symbol) -> bool
    def self.body_of?(call, body, name, kind)
      return false unless KINDS.fetch(kind).include?(call.name) && (call.receiver.nil? || call.receiver.is_a?(Prism::SelfNode))

      arguments = call.arguments&.arguments || []
      return call.block.equal?(body) || given?(arguments.first, body) if kind == :default_scope

      # A name the text builds, as a library's macro does, is taken from
      # the place Ruby gives, which only this block starts on.
      first = arguments.first
      return false if (first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)) && first.unescaped != name

      !first.nil? && given?(arguments[1], body)
    end

    # Whether the argument is the body, or a `lambda` or `proc` call whose
    # block it is.
    # @rbs argument: Prism::Node?
    # @rbs body: Prism::Node
    #: (Prism::Node?, Prism::Node) -> bool
    def self.given?(argument, body)
      argument.equal?(body) || (argument.is_a?(Prism::CallNode) && argument.block.equal?(body))
    end

    # The first return, next, break, redo, retry, or throw in the body: a
    # lambda's return gives its value from anywhere in it, and the others
    # leave in ways this reading does not follow. A next outside every
    # block, lambda, and loop of the body ends the body with its value, so
    # it goes into exits.
    # @rbs node: Prism::Node?
    # @rbs exits: Array[Prism::NextNode]
    # @rbs nested: bool
    #: (Prism::Node?, Array[Prism::NextNode], ?bool) -> Prism::Node?
    def self.leaves(node, exits, nested = false)
      return nil if node.nil?
      if node.is_a?(Prism::NextNode) && !nested
        exits << node
        return nil
      end
      return node if [Prism::ReturnNode, Prism::NextNode, Prism::BreakNode, Prism::RedoNode, Prism::RetryNode].any? { node.is_a?(_1) }
      return node if node.is_a?(Prism::CallNode) && node.receiver.nil? && %i[throw catch].include?(node.name)

      inner = nested || [Prism::BlockNode, Prism::LambdaNode, Prism::WhileNode, Prism::UntilNode, Prism::ForNode].any? { node.is_a?(_1) }
      node.compact_child_nodes.each { |child| (found = leaves(child, exits, inner)) and return found }
      nil
    end

    # Why the value of a node is not shown to be nil, false, or a relation,
    # nil when it is. The scopes it calls on self go into scopes.
    # @rbs node: Prism::Node?
    # @rbs scopes: Array[String]
    #: (Prism::Node?, Array[String]) -> String?
    def self.value(node, scopes)
      case node
      when nil, Prism::NilNode, Prism::FalseNode then nil
      when Prism::StatementsNode then value(node.body.last, scopes)
      when Prism::ParenthesesNode then value(node.body, scopes)
      when Prism::BeginNode
        return "its body ends with a begin that rescues or ensures (`#{node.slice}`)" if node.rescue_clause || node.ensure_clause || node.else_clause

        value(node.statements, scopes)
      when Prism::IfNode
        value(node.statements, scopes) || value(branch(node.subsequent), scopes)
      when Prism::UnlessNode
        value(node.statements, scopes) || value(node.else_clause&.statements, scopes)
      when Prism::CallNode then relation(node, scopes)
      when Prism::LocalVariableReadNode
        local(node).then { |written| written ? value(written, scopes) : "its body ends with `#{node.slice}`, a local sigfactory does not follow" }
      else "its body ends with `#{node.slice}`, which sigfactory does not know to give a relation"
      end
    end

    # The statements of an elsif or an else.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> Prism::Node?
    def self.branch(node)
      node.is_a?(Prism::ElseNode) ? node.statements : node
    end

    # Why the call is not shown to give a relation, nil when it is. With a
    # model, the call is on a relation of that model, written from its
    # class's constant, and a scope it leans on is written `Model.name`.
    # @rbs node: Prism::CallNode
    # @rbs scopes: Array[String]
    # @rbs model: String?
    #: (Prism::CallNode, Array[String], ?String?) -> String?
    def self.relation(node, scopes, model = nil)
      unknown = "its body ends with `#{node.slice}`, which sigfactory does not know to give a relation"
      return unknown if node.block || node.safe_navigation?

      name = node.name.to_s
      receiver = node.receiver
      if name == "merge"
        # merge adds what its argument holds, so it groups only where the
        # argument does: a relation of a model shown the same way.
        arguments = node.arguments&.arguments || []
        return unknown unless arguments.size == 1 && merged(arguments.fetch(0), scopes).nil?

        return relation_or_self(receiver, scopes, unknown, model)
      end
      if model.nil? && (receiver.nil? || receiver.is_a?(Prism::SelfNode))
        return chain_reason(node) if name == "where" && !passes_one?(node)
        return nil if RELATION.include?(name)
        return unknown unless scope_name?(name)

        scopes << name
        return nil
      end

      if CHAIN.include?(name)
        return unknown unless receiver.is_a?(Prism::CallNode) && receiver.name == :where && receiver.arguments.nil? && receiver.block.nil?

        return relation_or_self(receiver.receiver, scopes, unknown, model)
      end
      return chain_reason(node) if name == "where" && !passes_one?(node)
      return relation_or_self(receiver, scopes, unknown, model) if RELATION.include?(name)
      return unknown unless scope_name?(name)

      # A relation answers a scope of its model as the class does, with the
      # relation's own conditions around the body.
      scopes << (model ? "#{model}.#{name}" : name)
      relation_or_self(receiver, scopes, unknown, model)
    end

    # Whether the call passes at least one argument whatever its splats
    # hold. `where` with none gives a WhereChain, not a relation, and a
    # splat of an empty array or a keyword splat of an empty hash passes
    # none, so only a plain argument or a keyword written out counts.
    # @rbs node: Prism::CallNode
    #: (Prism::CallNode) -> bool
    def self.passes_one?(node)
      (node.arguments&.arguments || []).any? do |argument|
        case argument
        when Prism::SplatNode, Prism::ForwardingArgumentsNode then false
        when Prism::KeywordHashNode then argument.elements.any? { !_1.is_a?(Prism::AssocSplatNode) }
        else true
        end
      end
    end

    # Why a `where` that may pass no argument is not shown to give a relation.
    # @rbs node: Prism::CallNode
    #: (Prism::CallNode) -> String
    def self.chain_reason(node)
      "its body ends with `#{node.slice}`, which may pass `where` no argument, and `where` with none gives a WhereChain, not a relation"
    end

    # Why the argument of a merge is not shown to be a relation that
    # nothing groups, nil when it is: a relation of the model itself, or
    # one written from another model's constant.
    # @rbs node: Prism::Node
    # @rbs scopes: Array[String]
    #: (Prism::Node, Array[String]) -> String?
    def self.merged(node, scopes)
      unknown = "it merges `#{node.slice}`, which sigfactory does not know to be a relation"
      return unknown unless node.is_a?(Prism::CallNode)

      # @type var root: Prism::Node?
      root = node
      root = root.receiver while root.is_a?(Prism::CallNode)
      model = root.is_a?(Prism::ConstantReadNode) || root.is_a?(Prism::ConstantPathNode) ? root.slice.delete_prefix("::") : nil
      return unknown unless model || root.nil? || root.is_a?(Prism::SelfNode)

      relation(node, scopes, model) && unknown
    end

    # The value of the one write of the local, where the body has one
    # (settled_locals) and the value does not read the local itself.
    # @rbs node: Prism::LocalVariableReadNode
    #: (Prism::LocalVariableReadNode) -> Prism::Node?
    def self.local(node)
      locals = Thread.current[LOCALS] || {} #: Hash[Symbol, Prism::Node?]
      written = locals[node.name]
      return nil if written.nil? || reads?(written, node.name)

      written
    end

    # @rbs node: Prism::Node
    # @rbs name: Symbol
    #: (Prism::Node, Symbol) -> bool
    def self.reads?(node, name)
      return true if node.is_a?(Prism::LocalVariableReadNode) && node.name == name

      node.compact_child_nodes.any? { reads?(_1, name) }
    end

    # Whether a call of the name may be another scope of the model: a name
    # the query methods do not hold, which a relation hands on to its
    # class. Whether it is one, shown to give the relation, is the
    # caller's to settle.
    # @rbs name: String
    #: (String) -> bool
    def self.scope_name?(name)
      name.match?(/\A[a-z_]\w*[?!]?\z/) && !(RELATION.include?(name) || CHAIN.include?(name) || UNREAD.include?(name))
    end

    # Why a receiver is not self or a relation, nil when it is one.
    # @rbs node: Prism::Node?
    # @rbs scopes: Array[String]
    # @rbs unknown: String
    # @rbs model: String?
    #: (Prism::Node?, Array[String], String, ?String?) -> String?
    def self.relation_or_self(node, scopes, unknown, model = nil)
      return model ? unknown : nil if node.nil? || node.is_a?(Prism::SelfNode)
      return (node.slice.delete_prefix("::") == model ? nil : unknown) if node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode)
      if node.is_a?(Prism::LocalVariableReadNode)
        written = local(node)
        return unknown unless written
        # A local of nil makes the call raise, which gives no value.
        return nil if written.is_a?(Prism::NilNode)
        return unknown unless written.is_a?(Prism::CallNode)

        return relation(written, scopes, model) && unknown
      end
      return unknown unless node.is_a?(Prism::CallNode)

      relation(node, scopes, model) && unknown
    end
  end
end

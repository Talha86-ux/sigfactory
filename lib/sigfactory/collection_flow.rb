# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require_relative "closed_world"
require "set"

module Sigfactory
  # A container type at construction is not evidence for its contents
  # after mutation. Keep aliases of local and memoized literals together.
  class CollectionFlow
    # @rbs @literal: Set[Prism::Node]
    # @rbs @keys: Set[[String, Integer, String, String]]
    # @rbs @hashes: Set[[String, Integer, String, Integer]]
    # @rbs @named: Set[String]

    MUTATORS = %i[push << append prepend unshift insert concat replace []= fill map! collect! flatten!
                  store merge! update transform_values! transform_keys! default= default_proc=].freeze #: Array[Symbol]

    # The calls that hand out the receiver's methods or the receiver as
    # self, to be called later or with a body the text does not show.
    REFLECTS = %i[method public_method singleton_method define_singleton_method instance_eval instance_exec
                  instance_variable_get extend singleton_class].freeze #: Array[Symbol]

    # The calls that read or write the locals of the frame they run in,
    # through a binding or a string.
    FRAMES = %i[binding eval instance_eval class_eval module_eval].freeze #: Array[Symbol]

    # The methods of Array and Hash, and of every object, that can give
    # back their receiver itself, as `to_h` on a Hash or `itself` does,
    # beside those that end in `!` or take a block.
    SELF_RETURNING = %i[itself then yield_self tap to_h to_hash to_a to_ary freeze compare_by_identity rehash replace update concat
                        push append << prepend unshift insert fill keep_if delete_if each each_pair each_key each_value
                        each_with_index each_entry each_slice each_cons reverse_each cycle each_index combination permutation
                        repeated_combination repeated_permutation product].freeze #: Array[Symbol]

    # A send by a literal name is the call it names; one by any other name
    # may be any mutator, so it changes its receiver too.
    SENDS = ClosedWorld::SENDS #: Array[Symbol]

    attr_reader :defs #: Set[[String, Integer]]
    attr_reader :lines #: Set[[String, Integer]]

    # In exposed, every instance variable: a read by a name the text does
    # not give.
    ANY_VARIABLE = "@*" #: String

    # The calls that run a block or a string with their receiver as self.
    EVALS = %i[instance_eval instance_exec class_eval class_exec module_eval module_exec].freeze #: Array[Symbol]

    # The calls that make a method from a block.
    DEFINES = %i[define_method define_singleton_method].freeze #: Array[Symbol]

    # The calls that make a method public or protected by its name.
    VISIBILITY = %i[public protected public_class_method public_constant module_function].freeze #: Array[Symbol]

    # In named, every method: a send or a method object by a name the
    # text does not give.
    ANY_NAME = "*" #: String

    # The name a symbol or string literal gives, nil for any other node.
    # A string of bytes that are not valid in its encoding, such as a
    # file's magic number, names no method, and String#to_sym raises on it.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> Symbol?
    def self.literal_name(node)
      return unless node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)

      text = node.unescaped
      text.to_sym if text.valid_encoding?
    end

    # The method names the texts give as a literal symbol or string, or as
    # the old name of an alias, with ANY_NAME for a send or a method object
    # by a name they do not give: a private method that one of them names
    # may be called from anywhere, as `q.send(:table)` or a public alias.
    # @rbs texts: Array[String]
    #: (Array[String]) -> Set[String]
    def self.named(texts)
      found = Set.new #: Set[String]
      texts.each do |text|
        nodes = [Prism.parse(text).value] #: Array[Prism::Node]
        nodes.each do |node|
          nodes.concat(node.compact_child_nodes)
          case node
          when Prism::SymbolNode, Prism::StringNode then found << node.unescaped
          when Prism::AliasMethodNode
            old = node.old_name
            found << ANY_NAME unless old.is_a?(Prism::SymbolNode) && (name = literal_name(old)) && !(DEFINES + EVALS + SENDS + VISIBILITY).include?(name)
          when Prism::CallNode
            # A block or a string run with another object as self calls
            # its private methods, and a visibility call by names the text
            # does not give may make any of them public.
            arguments = node.arguments&.arguments || []
            called = node.name
            # A send by a literal name is the call it names.
            if SENDS.include?(called) && (sent = literal_name(arguments.first))
              called = sent
              arguments = arguments.drop(1)
            end
            if EVALS.include?(called) && (node.block || !arguments.empty?)
              found << ANY_NAME
              next
            end
            # A module made from a block can be mixed into any object, so
            # a def in it calls private methods the text does not name.
            if called == :new && node.block && %w[Module Class ::Module ::Class].include?(node.receiver&.slice.to_s)
              found << ANY_NAME
              next
            end
            # An alias of a definer or an eval is one under another name.
            if called == :alias_method
              old = arguments[1]
              literal = literal_name(old)
              found << ANY_NAME if literal.nil? || (DEFINES + EVALS + SENDS + VISIBILITY).include?(literal)
            end
            # A method made from a block runs it with the object as self,
            # so its body calls private methods the text does not name.
            if DEFINES.include?(called) && (node.block || arguments.length > 1)
              found << ANY_NAME
              next
            end
            if VISIBILITY.include?(called)
              found << ANY_NAME unless arguments.all? { _1.is_a?(Prism::SymbolNode) || _1.is_a?(Prism::StringNode) || _1.is_a?(Prism::DefNode) }
              next
            end
            next unless SENDS.include?(node.name) || REFLECTS.first(3).include?(node.name) || %i[instance_method public_instance_method].include?(node.name)

            first = arguments.first
            found << ANY_NAME unless first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)
          end
        end
      end
      texts.each { |text| module_calls(Prism.parse(text).value, false, found) }
      found
    end

    # Adds the names a def of a module, or code outside every class, calls
    # with no receiver: a module can be mixed into any object, and code at
    # the top runs on main, whose private methods every object answers, so
    # such a call can reach a private method of any class.
    # @rbs node: Prism::Node
    # @rbs in_class: bool
    # @rbs found: Set[String]
    #: (Prism::Node, bool, Set[String]) -> void
    def self.module_calls(node, in_class, found)
      inner = case node
              when Prism::ClassNode then true
              when Prism::ModuleNode then false
              else in_class
              end
      found << node.name.to_s if node.is_a?(Prism::CallNode) && node.receiver.nil? && !in_class
      node.compact_child_nodes.each { module_calls(_1, inner, found) }
    end

    # The calls on a hash that return an element, a count, a truth, or a
    # new collection, and never the hash itself or a change of it.
    HASH_READS = %i[[] fetch key? has_key? include? member? size length count empty? any? none? dig values_at keys values].freeze #: Array[Symbol]

    # Forwardable's definers, which read their accessor by its name.
    DELEGATORS = %i[def_delegator def_delegators def_instance_delegator def_instance_delegators delegate instance_delegate
                    def_single_delegator def_single_delegators single_delegate].to_set.freeze #: Set[Symbol]

    # The names that reach an instance variable by reflection or run code
    # the text does not show: a call of one, a symbol of one (a method
    # object, a send), or a send by a name the text does not give.
    REFLECTION = %i[instance_variable_get instance_variable_set instance_variables remove_instance_variable binding
                    eval instance_eval instance_exec class_eval class_exec module_eval module_exec].freeze #: Array[Symbol]

    # The instance variables that hold a hash literal and that the texts
    # touch only in the shapes listed here, so no code can change or
    # hand out the hash: every write is a hash literal of literal keys and
    # values, and every read is the receiver of one of HASH_READS. A text
    # that names a REFLECTION or sends a name it does not give leaves no
    # variable listed. Every other variable that holds a hash literal is
    # taken as changed, whatever the scan finds.
    # @rbs texts: Array[String]
    #: (Array[String]) -> [Set[String], Set[String]]
    def self.held_hashes(texts)
      holding = Set.new #: Set[String]
      bad = Set.new #: Set[String]
      loud = false
      scalar = [Prism::StringNode, Prism::SymbolNode, Prism::IntegerNode, Prism::FloatNode, Prism::NilNode, Prism::TrueNode, Prism::FalseNode]
      literal = lambda do |value|
        value.is_a?(Prism::HashNode) && value.elements.all? do |pair|
          pair.is_a?(Prism::AssocNode) && scalar.any? { pair.key.is_a?(_1) } && scalar.any? { pair.value.is_a?(_1) }
        end
      end
      texts.each do |text|
        result = Prism.parse(text)
        next loud = true unless result.success?

        stack = [[result.value, nil]] #: Array[[Prism::Node, Prism::Node?]]
        while (pair = stack.pop)
          node, parent = pair
          case node
          when Prism::InstanceVariableWriteNode
            name = node.name.to_s
            holding << name if node.value.is_a?(Prism::HashNode) && !node.value.elements.empty?
            bad << name unless literal.(node.value)
          when Prism::InstanceVariableReadNode
            bad << node.name.to_s unless parent.is_a?(Prism::CallNode) && parent.receiver.equal?(node) && HASH_READS.include?(parent.name)
          when Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableTargetNode
            bad << node.name.to_s
          when Prism::SymbolNode, Prism::StringNode
            loud ||= REFLECTION.include?(literal_name(node))
            # A name of a variable as a value hands the variable to code
            # that reads it by that name, as Forwardable's
            # `def_delegator :@h, :store` does, with no read in the text.
            bad << node.unescaped if node.unescaped.start_with?("@")
          when Prism::InterpolatedSymbolNode, Prism::InterpolatedStringNode
            first = node.parts.first
            loud ||= first.is_a?(Prism::StringNode) && first.unescaped.start_with?("@")
          when Prism::CallNode
            # A delegator whose accessor the text does not spell may name
            # any variable.
            if DELEGATORS.include?(node.name)
              accessor = node.arguments&.arguments&.first
              named = ->(arg) { arg.is_a?(Prism::SymbolNode) || arg.is_a?(Prism::StringNode) } #: ^(Prism::Node?) -> bool
              loud ||= if accessor.is_a?(Prism::KeywordHashNode) || accessor.is_a?(Prism::HashNode)
                         !accessor.elements.all? { _1.is_a?(Prism::AssocNode) && named.(_1.value) }
                       else
                         !named.(accessor)
                       end
            end
            loud ||= REFLECTION.include?(node.name)
            if SENDS.include?(node.name)
              first = node.arguments&.arguments&.first
              loud ||= !(first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode))
            end
          end
          node.compact_child_nodes.each { stack << [_1, node] }
        end
      end
      held = loud ? Set.new : holding - bad #: Set[String]
      [held, holding - held]
    end

    # In exposed, the variables of every owner.
    ANY_OWNER = "*" #: String

    # The instance variables the texts read by name from outside the
    # object's own methods' text, as `instance_variable_get(:@x)`, with
    # ANY_VARIABLE for a name the text does not give. Code outside the
    # texts reading a variable by reflection is outside what sigfactory
    # sees, as a write by reflection there is.
    # @rbs texts: Array[String]
    #: (Array[String]) -> Set[String]
    def self.reflected(texts)
      found = Set.new #: Set[String]
      texts.each do |text|
        next unless text.include?("instance_variable_get") || text.match?(/\b(?:send|__send__|method)\b/)

        nodes = [Prism.parse(text).value] #: Array[Prism::Node]
        nodes.each do |node|
          nodes.concat(node.compact_child_nodes)
          if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)
            found << ANY_VARIABLE if node.unescaped == "instance_variable_get"
            next
          end
          next unless node.is_a?(Prism::CallNode)

          # A send by a name the text does not give may be
          # instance_variable_get, and one by a literal name is a mention of
          # that name, read above.
          if SENDS.include?(node.name)
            name = node.arguments&.arguments&.first
            found << ANY_VARIABLE unless name.is_a?(Prism::SymbolNode) || name.is_a?(Prism::StringNode)
            next
          end
          next unless node.name == :instance_variable_get

          first = node.arguments&.arguments&.first
          found << (first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? first.unescaped : ANY_VARIABLE)
        end
      end
      found
    end

    # exposed holds, by owner, the instance variables an attribute reader
    # hands out or the texts read by reflection (ANY_OWNER for every
    # owner): code outside the texts may change the collection one holds.
    # @rbs code: Assigned::Code
    # @rbs exposed: Hash[String, Set[String]]
    # @rbs related: Hash[String, Array[String]]
    # @rbs named: Set[String]
    # @rbs unheld: Set[String]
    #: (Assigned::Code, ?Hash[String, Set[String]], ?Hash[String, Array[String]], ?Set[String], ?Set[String]) -> void
    def initialize(code, exposed = {}, related = {}, named = Set.new, unheld = Set.new)
      @named = named
      @defs = Set.new
      @lines = Set.new
      @literal = Set.new #: Set[Prism::Node]
      @keys = Set.new #: Set[[String, Integer, String, String]]
      @hashes = Set.new #: Set[[String, Integer, String, Integer]]
      # The instances of a class run the methods of the classes it is
      # related to, and of any module, so a variable one of those changes
      # or hands out is changed in the class too: a first scan finds them,
      # and a second takes them in.
      everywhere = exposed.fetch(ANY_OWNER, Set.new) | unheld
      own = code.classes.to_h { |name, body| [name, exposed.fetch(name, Set.new)] }
      first = code.classes.to_h { |name, body| [name, scan(body.defs.values, own.fetch(name) | everywhere)] }
      mixed = code.modules.each_value.map { scan(_1.defs.values, everywhere) }.reduce(Set.new, :|) #: Set[String]
      code.classes.each do |name, body|
        family = related.fetch(name, []).flat_map { first.fetch(_1, Set.new).to_a + own.fetch(_1, Set.new).to_a }
        scan(body.defs.values, own.fetch(name) | everywhere | mixed | family.to_set)
      end
    end

    # @rbs methods: Array[Assigned::Def]
    # @rbs exposed: Set[String]
    #: (Array[Assigned::Def], ?Set[String]) -> Set[String]
    def scan(methods, exposed = Set.new)
      edges = [] #: Array[[String, String]]
      arrays = Set.new #: Set[String]
      changed = Set.new #: Set[String]
      uses = {} #: Hash[Assigned::Def, Set[String]]
      params = methods.to_h { [_1.node.name, _1.node.parameters] }
      exposing = Set.new #: Set[String]
      flat = flat_literals(methods)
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
            if receiver && %i[tap then yield_self].include?(node.name) && node.block
              alias_name = yielded(node.block)
              if alias_name
                edges << [receiver, "#{fn.name}:#{alias_name}"]
              else
                changed << receiver
              end
            end
            changed << receiver if receiver && (MUTATORS.include?(node.name) || REFLECTS.include?(node.name) || mutating_send?(node))
          end
        end
        # A binding or a string run in the frame reaches every local of the
        # def by name, and so may a send by a name the text does not give.
        framed = nodes.any? do |node|
          next false unless node.is_a?(Prism::CallNode)

          sent = sent_name(node)
          (FRAMES.include?(node.name) && (node.name == :binding || node.arguments)) ||
            (SENDS.include?(node.name) && (sent.nil? || FRAMES.include?(sent)))
        end
        if framed
          nodes.each { changed << "#{fn.name}:#{_1.name}" if _1.is_a?(Prism::LocalVariableWriteNode) || _1.is_a?(Prism::LocalVariableTargetNode) }
        end
        # A method's result leaves the texts unless it is private: code
        # outside them may change a collection it hands out, or one held in
        # it. new hands out the object, not what initialize ends with.
        if (entry.visibility != :private || @named.include?(fn.name.to_s) || @named.include?(ANY_NAME)) && fn.name != :initialize
          last = fn.body.is_a?(Prism::StatementsNode) ? fn.body.body.last : fn.body
          outs = [last] #: Array[Prism::Node?]
          nodes.each { outs << _1.arguments&.arguments&.first if _1.is_a?(Prism::ReturnNode) }
          outs.each { (out = handed(fn.name, _1, flat)) && exposing << out }
        end
        body = fn.body
        if body.is_a?(Prism::StatementsNode)
          last = body.body.last
          result = reference(fn.name, last)
          edges << [fn.name.to_s, result] if result
        end
      end
      # A local the method made itself is a new collection on each call,
      # so only the instance variables it may be count.
      loop do
        size = exposing.size
        edges.each { |a, b| exposing << a << b if exposing.include?(a) || exposing.include?(b) }
        break if exposing.size == size
      end
      changed.merge(exposing.select { _1.start_with?("@") })
      changed.merge(exposed)
      arrays.each { changed << _1 if _1.start_with?("@") } if exposed.include?(ANY_VARIABLE)
      [arrays, changed].each do |set|
        loop do
          size = set.size
          edges.each do |a, b|
            set << a << b if set.include?(a) || set.include?(b)
          end
          break if set.size == size
        end
      end
      variables = changed.select { _1.start_with?("@") }.to_set
      return variables if changed.empty? || arrays.empty?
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
      variables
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

    # The name a send gives as a literal, nil for any other.
    # @rbs call: Prism::CallNode
    #: (Prism::CallNode) -> Symbol?
    def sent_name(call)
      return unless SENDS.include?(call.name)

      CollectionFlow.literal_name(call.arguments&.arguments&.first)
    end

    # The names of a scan whose every write is a collection literal of
    # scalars, keys and values alike: an element read from one is no
    # collection that the reader shares.
    # @rbs methods: Array[Assigned::Def]
    #: (Array[Assigned::Def]) -> Set[String]
    def flat_literals(methods)
      flat = Set.new #: Set[String]
      other = Set.new #: Set[String]
      methods.each do |entry|
        fn = entry.node
        nodes = [fn] #: Array[Prism::Node]
        nodes.each { nodes.concat(_1.compact_child_nodes) }
        nodes.each do |node|
          case node
          when Prism::LocalVariableWriteNode, Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode
            name = node.is_a?(Prism::LocalVariableWriteNode) ? "#{fn.name}:#{node.name}" : node.name.to_s
            (scalars?(node.value) ? flat : other) << name
          when Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableAndWriteNode,
               Prism::LocalVariableOrWriteNode
            other << "#{fn.name}:#{node.name}"
          when Prism::InstanceVariableTargetNode, Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableAndWriteNode
            other << node.name.to_s
          end
        end
      end
      flat - other
    end

    # Whether a node is a collection literal whose every key and value is
    # a scalar literal.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> bool
    def scalars?(node)
      case node
      when Prism::ArrayNode then node.elements.all? { scalar?(_1) }
      when Prism::HashNode then node.elements.all? { _1.is_a?(Prism::AssocNode) && scalar?(_1.key) && scalar?(_1.value) }
      else false
      end
    end

    # The name whose collection a value may be, or hold, as a method hands
    # it out: the variable itself, a call on it that can give back its
    # receiver, or an element of one not known to hold only scalars.
    # @rbs method: Symbol
    # @rbs node: Prism::Node?
    # @rbs flat: Set[String]
    #: (Symbol, Prism::Node?, Set[String]) -> String?
    def handed(method, node, flat)
      case node
      when Prism::LocalVariableReadNode, Prism::LocalVariableWriteNode then "#{method}:#{node.name}"
      when Prism::InstanceVariableReadNode, Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode then node.name.to_s
      when Prism::ParenthesesNode then handed(method, node.body, flat)
      when Prism::StatementsNode then handed(method, node.body.last, flat)
      when Prism::CallNode
        return node.name.to_s if node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)

        receiver = handed(method, node.receiver, flat)
        return unless receiver

        named = SENDS.include?(node.name) ? sent_name(node) : node.name
        returns_self = named.nil? || node.block || named.end_with?("!") || SELF_RETURNING.include?(named) ||
                       MUTATORS.include?(named) || REFLECTS.include?(named) || SENDS.include?(named)
        returns_self || !flat.include?(receiver) ? receiver : nil
      end
    end

    # @rbs call: Prism::CallNode
    #: (Prism::CallNode) -> bool
    def mutating_send?(call)
      return false unless SENDS.include?(call.name)

      name = CollectionFlow.literal_name(call.arguments&.arguments&.first)
      name.nil? || MUTATORS.include?(name)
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

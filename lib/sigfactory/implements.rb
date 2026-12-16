# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require_relative "specs"

module Sigfactory
  # Tells the type checker which class or module the defs of a block
  # define. Steep takes a def in a block as a method of the class or module
  # around the block, but Ruby defines it on the receiver of class_eval:
  # the module ActiveSupport::Concern makes for `class_methods do`, the
  # module Active Record makes for the block of `has_many :items do`, or
  # the class `X = Data.define(:a) do` makes. Steep reads `@implements` in a
  # block as that receiver, and scarp does as Steep does, so this writes
  # the annotation at the end of the line the block opens on, where it
  # moves no line and no column the checker reports. It writes one only
  # for a block that defines a method, for a name known says a signature
  # declares, since the checker stops on a name it cannot find, and only on
  # a line with nothing after `do` but the block's parameters. It is pure:
  # a Ruby text in, the text to check out. It knows Prism and nothing of
  # Steep, Rails, or files.
  module Implements
    # The calls whose block Ruby runs on the class or module they make.
    MAKERS = { "Data" => "define", "Struct" => "new", "Class" => "new", "Module" => "new" }.freeze #: Hash[String, String]

    # The text with a note at the end of each named line that says what
    # self is in the def or block that opens there: the line, and the type.
    # The caller names lines that end where a note can go, so no line and
    # no column moves.
    # @rbs text: String
    # @rbs notes: Hash[Integer, String]
    #: (String, Hash[Integer, String]) -> String
    def self.noted(text, notes)
      return text if notes.empty?

      lines = text.lines
      notes.each do |line, type|
        at = lines[line - 1] or next
        lines[line - 1] = "#{at.chomp} # @type self: #{type}#{"\n" if at.end_with?("\n")}"
      end
      lines.join
    end

    # The text with a note at the end of each named line that gives an
    # instance variable its type in the def the line belongs to: the line,
    # and the variable's name and type. The checker never narrows an
    # instance variable, so a def whose reads are all guarded says the
    # type there (Guarded). The caller names lines where a note can go.
    # @rbs text: String
    # @rbs notes: Hash[Integer, [String, String]]
    #: (String, Hash[Integer, [String, String]]) -> String
    def self.held(text, notes)
      return text if notes.empty?

      lines = text.lines
      notes.each do |line, (name, type)|
        at = lines[line - 1] or next
        lines[line - 1] = "#{at.chomp} # @type ivar #{name}: #{type}#{"\n" if at.end_with?("\n")}"
      end
      lines.join
    end

    # The text with the annotations added, or the same text when no block
    # needs one.
    # self_of gives, by the module a class_methods or an association block
    # defines its methods in, the type of what runs them: the singleton of
    # the class Ruby extends with the module, or the association's proxy,
    # which extends it, or the one model that includes a module. Each
    # method of the block or module that ends with `end` then
    # says so in a `@type self` on its def line, since RBS gives a module
    # neither as its self.
    # @rbs text: String
    # @rbs known: ^(String) -> bool
    # instance_of gives, by a class or module, the type of an instance of
    # it, or of what includes it: the blocks of callbacks such as
    # `before_action do` run on that instance, where Steep reads the self
    # of the class body.
    # @rbs self_of: ^(String) -> String?
    # @rbs instance_of: ^(String) -> String?
    # path, from the root, names the module a Module.new block makes for
    # self_of, as `<concern:path:line>` with the line of its included block.
    # @rbs path: String?
    #: (String, ^(String) -> bool, ?^(String) -> String?, ?^(String) -> String?, ?String?) -> String
    def self.annotate(text, known, self_of = ->(_) {}, instance_of = ->(_) {}, path = nil)
      return text unless text.include?(" do") || text.include?("module ")

      result = Prism.parse(text)
      return text unless result.success?

      found = [] #: Array[Found]
      callbacks = [] #: Array[Callback]
      walk(result.value, [], found, callbacks)
      lines = text.lines
      notes = {} #: Hash[Integer, String]
      # RSpec runs an example group's block on the class it makes for the
      # group, and the defs there are that class's (Specs).
      if path
        result.value.statements.body.each do |node|
          matcher = Specs.matcher(node, path) or next
          name, line, = matcher
          notes[line] = "@implements ::#{name}" if known.call(name)
        end
        Specs.groups(result.value, path).each { notes[_1.line] = "@implements ::#{_1.name}" if known.call(_1.name) }
      end
      found.each do |each|
        name = owned(each.name, instance_of) or next
        each = each.with(name: name)
        next unless known.call(name)

        unless each.block
          # A concern's own `module ClassMethods` is a module RBS knows, so
          # a def that cannot take a note keeps the module as self.
          selfish = self_of.call(each.name) or next
          each.defs.each { notes[_1] ||= "@type self: #{selfish}" if _1 }
          next
        end
        next if notes.key?(each.line)

        if each.run_elsewhere
          # Without its own self, a method would run on the module and
          # refuse every call to the class or the proxy, which is worse
          # than what the checker says of the block as it is.
          selfish = self_of.call(each.name)
          next unless selfish && each.defs.none?(&:nil?)

          each.defs.each { notes[_1] ||= "@type self: #{selfish}" if _1 }
        end
        notes[each.line] = "@implements ::#{each.name}"
      end
      if path && text.include?("Module.new")
        concerns(result.value).each do |line, included|
          selfish = self_of.call("<concern:#{path}:#{included}>")
          notes[line] = "@type self: #{selfish}" if selfish && !notes.key?(line)
        end
      end
      # A method installed by a class macro runs on an instance. The
      # enclosing def's self is the class that calls the macro.
      if path && text.include?("define_method")
        result.value.breadth_first_search do |node|
          if node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :define_method
            args = node.arguments&.arguments || []
            key = args.first
            line = do_line(node.block)
            if line && args.one? && key.is_a?(Prism::SymbolNode) && node.location.start_line == line &&
                lines.fetch(line - 1).match?(/\A[ \t]*define_method[ \t]+:[a-zA-Z_]\w*[!?=]?[ \t]+do\b/)
              owner = instance_of.call("<installed:#{path}:#{line}:#{key.unescaped}>")
              notes[line] ||= "@type self: #{owner}" if owner
            end
          end
          false
        end
      end
      callbacks.each do |each|
        next if notes.key?(each.line) || !(each.owner.start_with?(ON_LOAD, VIEW_TEST) || known.call(each.owner))

        selfish = instance_of.call(each.owner) or next
        notes[each.line] = "@type self: #{selfish}"
      end
      notes.each do |line, note|
        current = lines[line - 1] or next
        ending = current.end_with?("\n") ? "\n" : ""
        lines[line - 1] = "#{current.chomp} # #{note}#{ending}"
      end
      lines.join
    end

    # A block to annotate: the line it opens on, the module or class its
    # defs define, whether something other than that one runs them, and the
    # line of each def where it can take a note of its own, nil where it
    # cannot. A concern's `module ClassMethods` is found too, as no block:
    # it needs no `@implements`, only the self of its defs.
    Found = Data.define(
      :line, #: Integer
      :name, #: String
      :run_elsewhere, #: bool
      :defs, #: Array[Integer?]
      :block #: bool
    )

    # Where a block sits in a concern's `included do`, the name of what its
    # defs define starts from the class that includes the concern, which
    # INCLUDED marks with the concern's name.
    INCLUDED = /\A<included:([^>]+)>/ #: Regexp

    # The name with the class that includes the concern in place of the
    # mark, nil where no one class does; the name as it is without a mark.
    # @rbs name: String
    # @rbs instance_of: ^(String) -> String?
    #: (String, ^(String) -> String?) -> String?
    def self.owned(name, instance_of)
      if name.start_with?(ON_LOAD)
        base = instance_of.call(name)&.then { _1[/\Asingleton\(::([A-Z]\w*(?:::[A-Z]\w*)*)\)\z/, 1] }
        return base
      end
      concern = name[INCLUDED, 1] or return name
      owner = instance_of.call(concern)&.delete_prefix("::")
      owner&.match?(/\A[A-Z]\w*(::[A-Z]\w*)*\z/) ? name.sub(INCLUDED, owner) : nil
    end

    # The name a block of ActiveSupport.on_load stands for until
    # instance_of says the class or module it runs on: `<on_load:name>`.
    ON_LOAD = "<on_load:" #: String

    # A block Ruby runs on an instance of the class or module its call sits
    # in: the line it opens on and that class or module.
    Callback = Data.define(
      :line, #: Integer
      :owner #: String
    )

    # The class macros that run their block with an instance as self:
    # callbacks of controllers, models, jobs, and channels, and
    # content_security_policy, which runs it on the controller.
    INSTANCE_BLOCKS = %w[
      before_action after_action around_action
      prepend_before_action prepend_after_action prepend_around_action
      append_before_action append_after_action append_around_action
      content_security_policy rescue_from validate
      before_validation after_validation
      before_save after_save around_save before_create after_create around_create
      before_update after_update around_update before_destroy after_destroy around_destroy
      after_commit after_rollback after_create_commit after_update_commit after_destroy_commit after_save_commit
      after_initialize after_find after_touch
      before_enqueue after_enqueue around_enqueue before_perform after_perform around_perform
      before_subscribe after_subscribe before_unsubscribe after_unsubscribe
    ].map(&:to_sym).freeze #: Array[Symbol]

    # The associations whose block Active Record turns into a module the
    # association's proxy extends, named after the association.
    EXTENDED = %i[has_many has_and_belongs_to_many].freeze #: Array[Symbol]

    # Each block that needs an annotation, as the line it opens on and the
    # class or module its defs define.
    # @rbs node: Prism::Node
    # @rbs nesting: Array[String]
    # @rbs found: Array[Found]
    # @rbs callbacks: Array[Callback]
    #: (Prism::Node, Array[String], Array[Found], Array[Callback]) -> void
    def self.walk(node, nesting, found, callbacks)
      case node
      when Prism::ModuleNode, Prism::ClassNode
        written = node.constant_path
        name = Implements.path(written)
        # `module ::Foo` starts again from the top.
        inner = written.is_a?(Prism::ConstantPathNode) && written.parent.nil? ? [name] : [*nesting, name]
        if name
          class_methods(node, inner.join("::"), found)
          own_methods(node, inner.join("::"), found)
          instance_blocks(node, inner.join("::"), callbacks)
          view_test(node, inner.join("::"), callbacks)
        end
        node.body&.then { walk(_1, inner.compact, found, callbacks) } if name
        return
      when Prism::CallNode
        if node.receiver.nil? && node.name == :included && node.arguments.nil? && !nesting.empty? &&
           !nesting.first.to_s.start_with?("<") && (block = node.block).is_a?(Prism::BlockNode)
          # The block runs on the class that includes the concern, so an
          # association's module there is that class's.
          block.body&.then { walk(_1, ["<included:#{nesting.join("::")}>"], found, callbacks) }
          return
        end
        if node.name == :on_load && path(node.receiver || node) == "ActiveSupport" &&
           (hook = node.arguments&.arguments&.first).is_a?(Prism::SymbolNode)
          # Rails runs the block on the class or module that loads under the
          # name: its defs are that one's, and the rest runs on it.
          name = "#{ON_LOAD}#{hook.unescaped}>"
          block = node.block
          if block.is_a?(Prism::BlockNode) && defines?(block.body)
            block_of(node, name, false, found)
          elsif (line = do_line(block))
            callbacks << Callback.new(line: line, owner: name)
          end
        end
        if node.receiver.nil? && node.name == :class_methods && node.arguments.nil? && !nesting.empty?
          block_of(node, "#{nesting.join("::")}::ClassMethods", true, found)
        elsif node.receiver.nil? && EXTENDED.include?(node.name) && !nesting.empty? &&
              (association = node.arguments&.arguments&.first).is_a?(Prism::SymbolNode)
          # Active Record names the module with String#camelize, which an
          # inflection rule can spell another way; known then refuses it.
          extension = association.unescaped.split("_").map(&:capitalize).join
          block_of(node, "#{nesting.join("::")}::#{extension}AssociationExtension", true, found)
        end
      when Prism::ConstantWriteNode
        value = node.value
        if value.is_a?(Prism::CallNode) && (receiver = value.receiver).is_a?(Prism::ConstantReadNode) && MAKERS[receiver.name.to_s] == value.name.to_s
          block_of(value, [*nesting, node.name.to_s].join("::"), false, found)
        end
      end
      node.compact_child_nodes.each { walk(_1, nesting, found, callbacks) }
    end

    # The callback blocks in a class body, or in the `included do` block of
    # a module, which Ruby runs on the class that includes it.
    # @rbs node: Prism::ModuleNode | Prism::ClassNode
    # @rbs name: String
    # @rbs callbacks: Array[Callback]
    #: (Prism::ModuleNode | Prism::ClassNode, String, Array[Callback]) -> void
    def self.instance_blocks(node, name, callbacks)
      body = statements(node.body)
      if node.is_a?(Prism::ModuleNode)
        included = body.find { _1.is_a?(Prism::CallNode) && _1.receiver.nil? && _1.name == :included && _1.arguments.nil? }
        block = included.is_a?(Prism::CallNode) ? included.block : nil
        body = statements(block.is_a?(Prism::BlockNode) ? block.body : nil)
      end
      body.each do |call|
        next unless call.is_a?(Prism::CallNode) && call.receiver.nil? && INSTANCE_BLOCKS.include?(call.name)

        line = do_line(call.block) or next
        callbacks << Callback.new(line: line, owner: name)
      end
    end

    # The name a test class stands for until instance_of says what its
    # tests run on: `<view_test:name>`. Rails includes the helper a test of
    # Action View tests when it makes the test, which RBS cannot say of the
    # class itself: the helper's signature takes a view as self, which the
    # test is not. So the test's own blocks and defs say the test and the
    # helper joined, and a call there reaches the helper's def.
    VIEW_TEST = "<view_test:" #: String

    # The blocks of test, setup, and teardown in a class body, and its
    # defs, each where a note can go, for a class with a superclass:
    # instance_of says which of them test Action View.
    # @rbs node: Prism::ModuleNode | Prism::ClassNode
    # @rbs name: String
    # @rbs callbacks: Array[Callback]
    #: (Prism::ModuleNode | Prism::ClassNode, String, Array[Callback]) -> void
    def self.view_test(node, name, callbacks)
      return unless node.is_a?(Prism::ClassNode) && node.superclass

      owner = "#{VIEW_TEST}#{name}>"
      statements(node.body).each do |statement|
        line = if statement.is_a?(Prism::DefNode)
                 note_line(statement)
               elsif statement.is_a?(Prism::CallNode) && statement.receiver.nil? && %i[test setup teardown].include?(statement.name)
                 do_line(statement.block)
               end
        callbacks << Callback.new(line: line, owner: owner) if line
      end
    end

    # The line a block opens on, when it opens with `do` on a line that
    # ends with its parameters, where a comment can say its self.
    # @rbs block: Prism::Node?
    #: (Prism::Node?) -> Integer?
    def self.do_line(block) = Specs.do_line(block)

    # The block of the call, when it opens with `do` on a line that ends with
    # its parameters, and its body defines a method.
    # @rbs call: Prism::CallNode
    # @rbs name: String
    # @rbs run_elsewhere: bool
    # @rbs found: Array[Found]
    #: (Prism::CallNode, String, bool, Array[Found]) -> void
    def self.block_of(call, name, run_elsewhere, found)
      block = call.block
      return unless block.is_a?(Prism::BlockNode) && block.opening == "do" && defines?(block.body)

      opening = block.opening_loc
      rest = opening.slice_lines.byteslice((opening.start_column + 2)..).to_s
      return unless rest.match?(/\A[ \t]*(\|[^|#\n]*\|)?[ \t]*\r?\n?\z/)

      defs = statements(block.body).grep(Prism::DefNode).map { note_line(_1) }
      found << Found.new(line: opening.start_line, name: name, run_elsewhere: run_elsewhere, defs: defs, block: true)
    end

    # The `module ClassMethods` of a module that extends
    # ActiveSupport::Concern, which Ruby extends the including class with.
    # @rbs node: Prism::ModuleNode | Prism::ClassNode
    # @rbs name: String
    # @rbs found: Array[Found]
    #: (Prism::ModuleNode | Prism::ClassNode, String, Array[Found]) -> void
    def self.class_methods(node, name, found)
      body = statements(node.body)
      return unless node.is_a?(Prism::ModuleNode) && body.any? { concern?(_1) }

      body.each do |inner|
        next unless inner.is_a?(Prism::ModuleNode) && inner.constant_path.is_a?(Prism::ConstantReadNode) && inner.constant_path.name == :ClassMethods

        defs = statements(inner.body).grep(Prism::DefNode).map { note_line(_1) }
        found << Found.new(line: inner.location.start_line, name: "#{name}::ClassMethods", run_elsewhere: true, defs: defs, block: false)
      end
    end

    # The instance methods a module defines in its own body, which run on
    # whatever includes it. RBS gives a module no self but its self type, so
    # a module that one class alone includes can say that class is its self,
    # and reach the private methods the class has. A concern's ClassMethods
    # runs on the class, and class_methods notes it.
    # @rbs node: Prism::ModuleNode | Prism::ClassNode
    # @rbs name: String
    # @rbs found: Array[Found]
    #: (Prism::ModuleNode | Prism::ClassNode, String, Array[Found]) -> void
    def self.own_methods(node, name, found)
      return unless node.is_a?(Prism::ModuleNode) && !name.end_with?("ClassMethods")

      defs = statements(node.body).grep(Prism::DefNode).map { note_line(_1) }.compact
      found << Found.new(line: node.location.start_line, name: name, run_elsewhere: true, defs: defs, block: false) unless defs.empty?
    end

    # Each block of `Module.new do` that extends ActiveSupport::Concern and
    # calls `included do`, as the line the block opens on and the line of
    # the included block, which is where Ruby says the block is.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> Array[[Integer, Integer]]
    def self.concerns(node)
      found = [] #: Array[[Integer, Integer]]
      if node.is_a?(Prism::CallNode) && node.name == :new && (receiver = node.receiver).is_a?(Prism::ConstantReadNode) && receiver.name == :Module &&
         (line = do_line(node.block)) && (block = node.block).is_a?(Prism::BlockNode)
        body = statements(block.body)
        included = body.find { _1.is_a?(Prism::CallNode) && _1.receiver.nil? && _1.name == :included && _1.arguments.nil? }
        opened = included.block if included.is_a?(Prism::CallNode)
        found << [line, opened.opening_loc.start_line] if opened.is_a?(Prism::BlockNode) && body.any? { concern?(_1) }
      end
      node.compact_child_nodes.each { found.concat(concerns(_1)) }
      found
    end

    # Whether the statement is `extend ActiveSupport::Concern`.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> bool
    def self.concern?(node)
      node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :extend &&
        node.arguments&.arguments&.map { path(_1) } == ["ActiveSupport::Concern"]
    end

    # @rbs body: Prism::Node?
    #: (Prism::Node?) -> Array[Prism::Node]
    def self.statements(body)
      case body
      when Prism::StatementsNode then body.body
      when Prism::BeginNode then statements(body.statements)
      else []
      end
    end

    # The line of a def that ends with `end`, when nothing follows its
    # parameters there: a note in a comment there is inside the method.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> Integer?
    def self.note_line(node)
      return unless node.is_a?(Prism::DefNode) && node.receiver.nil? && node.end_keyword_loc

      head = [node.name_loc, node.rparen_loc, node.parameters&.location].compact.max_by(&:end_offset) or return
      rest = head.slice_lines.byteslice((head.end_column)..).to_s
      rest.match?(/\A[ \t]*\r?\n?\z/) && head.end_line == node.name_loc.start_line ? head.end_line : nil
    end

    # @rbs body: Prism::Node?
    #: (Prism::Node?) -> bool
    def self.defines?(body)
      case body
      when Prism::DefNode then body.receiver.nil?
      when Prism::StatementsNode, Prism::BeginNode then body.compact_child_nodes.any? { defines?(_1) }
      else false
      end
    end

    # A constant path as written, nil for one that starts from an
    # expression, which no text alone can name.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> String?
    def self.path(node)
      case node
      when Prism::ConstantReadNode then node.name.to_s
      when Prism::ConstantPathNode
        # Prism can recover an unfinished path with a missing name.
        name = node.name or return nil
        parent = node.parent
        return name.to_s if parent.nil?

        head = path(parent)
        head && "#{head}::#{name}"
      end
    end
  end
end

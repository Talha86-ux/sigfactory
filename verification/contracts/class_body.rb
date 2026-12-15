# frozen_string_literal: true

# Reads the class or module of a locked file by its whole name, for a
# contract whose premise sits in a class body and not in a method: what
# the class's superclass is, which mixins and aliases its body says as
# statements of their own, the value of a constant it assigns, and the
# methods it defines in a loop of class_eval. A line of text says that the
# line is somewhere in the file; the tree says where it runs.
#
# Boundary: it reads one file's text with Prism. It finds a class or a
# module by the nesting it is written in (`module A` around `class B`, or
# `class A::B`), and it reads only the statements at the top of that body:
# a call in a method, in a block, or under a condition is not one of them.
# It knows no gem and nothing of what a contract takes from the reading.

require "prism"

module Contracts
  module ClassBody
    module_function

    # The class or module node with this whole name, or nil when the file
    # does not parse or does not define it. A name that the file defines
    # twice gives the first one.
    def find(source, name)
      parsed = Prism.parse(source)
      parsed.success? ? scope(parsed.value.statements, name.delete_prefix("::"), nil) : nil
    end

    # The superclass of the class with this whole name, as written, without
    # a leading `::`. Nil for a module, a class with none, or no class.
    def superclass(source, name)
      node = find(source, name)
      node.superclass.slice.delete_prefix("::") if node.is_a?(Prism::ClassNode) && node.superclass
    end

    # Whether the body of the class or module says `verb Name` as a
    # statement of its own, with that one argument and no receiver or
    # block. `verb` is :include, :extend, or :prepend.
    def says?(source, name, verb, mixin)
      body = find(source, name)&.body
      return false unless body.is_a?(Prism::StatementsNode)
      body.body.any? do |node|
        node.is_a?(Prism::CallNode) && node.name == verb && !node.receiver && !node.block &&
          node.arguments&.arguments&.map { _1.slice.delete_prefix("::") } == [mixin.delete_prefix("::")]
      end
    end

    # The aliases that the body of the class or module says as statements
    # of their own, in order, each as [new name, old name]: `alias new old`
    # and `alias_method :new, :old`. A name in either form is a plain
    # symbol; an alias with another argument is not one of them.
    def aliases(source, name)
      body = find(source, name)&.body
      return [] unless body.is_a?(Prism::StatementsNode)
      body.body.filter_map do |node|
        names =
          case node
          when Prism::AliasMethodNode then [node.new_name, node.old_name]
          when Prism::CallNode
            node.arguments&.arguments if node.name == :alias_method && !node.receiver && !node.block
          end
        names.map(&:unescaped) if names&.size == 2 && names.all?(Prism::SymbolNode)
      end
    end

    # The value of a constant that the body of the class or module assigns
    # as a statement of its own, as written, without a `.freeze` at its
    # end. Nil when the body does not assign it there.
    def constant(source, name, constant)
      body = find(source, name)&.body
      return unless body.is_a?(Prism::StatementsNode)
      node = body.body.find { _1.is_a?(Prism::ConstantWriteNode) && _1.name.to_s == constant } or return
      value = node.value
      value = value.receiver if value.is_a?(Prism::CallNode) && value.name == :freeze && !value.arguments && value.receiver
      value.slice
    end

    # The methods that the body of the class or module defines in a loop as
    # a statement of its own, `LIST.each do |name| class_eval <<~TEXT ...
    # end`, in order, each as [list as written, the lines of the text]. A
    # line is stripped, empty lines are left out, and an interpolation
    # stays as written, such as `def #{name}(...)`. A loop with another
    # body, or a text that is not a heredoc, is not one of them.
    def evals(source, name)
      body = find(source, name)&.body
      return [] unless body.is_a?(Prism::StatementsNode)
      body.body.filter_map do |node|
        next unless node.is_a?(Prism::CallNode) && node.name == :each && node.receiver && !node.arguments
        block = node.block
        next unless block.is_a?(Prism::BlockNode) && block.body.is_a?(Prism::StatementsNode) && block.body.body.size == 1
        call = block.body.body.first
        next unless call.is_a?(Prism::CallNode) && call.name == :class_eval && !call.receiver && !call.block
        text = call.arguments&.arguments&.first
        next unless text.is_a?(Prism::InterpolatedStringNode) && text.opening&.start_with?("<<")
        written = text.parts.map { _1.is_a?(Prism::StringNode) ? _1.unescaped : _1.slice }.join
        [node.receiver.slice, written.lines.map(&:strip).reject(&:empty?)]
      end
    end

    def scope(statements, name, above)
      statements.body.each do |node|
        next unless node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode)
        whole = [above, node.constant_path.slice.delete_prefix("::")].compact.join("::")
        return node if whole == name
        next unless node.body.is_a?(Prism::StatementsNode) && name.start_with?("#{whole}::")
        found = scope(node.body, name, whole)
        return found if found
      end
      nil
    end
    private_class_method :scope
  end
end

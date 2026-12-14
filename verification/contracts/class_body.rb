# frozen_string_literal: true

# Reads the class or module of a locked file by its whole name, for a
# contract whose premise sits in a class body and not in a method: what
# the class's superclass is, and which mixins its body says as statements
# of their own. A line of text says that the line is somewhere in the
# file; the tree says where it runs.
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

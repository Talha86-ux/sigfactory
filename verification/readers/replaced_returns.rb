# frozen_string_literal: true

require "rbs"

# The members of an interface, written again with some returns replaced:
# a relation that keeps a module of its own (an association's extension,
# a scope's block, a through association, a concern's query) has the
# methods of the model's relation, where the steps named give that
# relation in place of the plain one.
#
# Boundary: it reads one parsed interface and writes RBS member text. It
# reads no file and knows no model.
module ReplacedReturns
  # A relation that select or reselect spawns keeps the scope's and the
  # association's extensions, as one that where spawns does. Their other
  # arms (a block's Array, the untyped one) stay as they are.
  KEPT = %i[select reselect].freeze

  # Each method of the interface, with every overload of a method named in
  # `selected` giving the replacement of its return, and select and
  # reselect giving it where their return is one that is replaced.
  def self.members(declaration, replacements, selected, excluding: [])
    declaration.members.grep(RBS::AST::Members::MethodDefinition).filter_map do |method|
      next if excluding.include?(method.name)
      overloads = method.overloads.map do |overload|
        annotation = overload.method_type
        original = annotation.type.return_type.to_s
        if selected.include?(method.name) || (KEPT.include?(method.name) && replacements.key?(original))
          annotation.to_s.delete_suffix(original) + replacements.fetch(original)
        else
          annotation.to_s
        end
      end
      "  def #{method.name}: #{overloads.join("\n    | ")}\n"
    end.join
  end
end

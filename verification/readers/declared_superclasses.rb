# frozen_string_literal: true

require "rbs"

# The superclass of each class that an RBS text declares, as the text
# declares it, by the class's full name. A contract that declares a
# library's class with its superclass writes it there, so a stage after
# it reads the class's place from the signatures and from no list of its
# own: the signatures stay the one source.
#
# A class that the text opens more than once takes the superclass that one
# of its declarations names; RBS refuses two that name different ones. A
# class that no declaration gives a superclass maps to nil. A superclass
# written relative to a module is kept as written: the text alone does not
# say which class it names, so it reaches no full name.
module DeclaredSuperclasses
  def self.of(text) = self.in(RBS::Parser.parse_signature(text).last)

  # The same, for declarations already parsed.
  def self.in(declarations)
    found = {}
    walk = lambda do |entry, outer|
      next unless entry.respond_to?(:members) && entry.respond_to?(:name)
      written = entry.name.to_s
      full = written.start_with?("::") || outer.empty? ? written.delete_prefix("::") : "#{outer}::#{written}"
      if entry.is_a?(RBS::AST::Declarations::Class)
        named = entry.super_class&.name&.to_s
        named = named.delete_prefix("::") if named&.start_with?("::")
        found[full] = found[full] || named
      end
      entry.members.each { walk.(_1, full) }
    end
    declarations.each { walk.(_1, "") }
    found
  end

  # Whether a class's superclasses, as the text declares them, reach one
  # of the bases. A chain that leaves the declared classes, or comes back
  # on itself, reaches none.
  def self.reaches?(name, bases, declared)
    seen = []
    while declared.key?(name) && !seen.include?(name)
      seen << name
      name = declared.fetch(name)
      return true if bases.include?(name)
    end
    false
  end
end

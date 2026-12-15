# frozen_string_literal: true

# The saved world: the signatures of a run with the class of a model as
# its saved record, where a contract said what a saved record gives
# (`page.when_saved`).
#
# The signatures of the stages keep the nil of a reader that is nil only
# until its record is saved, because a record from `new` gives it. The
# checker then refuses every call on such a reader, also where the record
# is one that the database holds. So the pipeline writes a second text at
# the end, in two steps:
#
#   of       the class holds each such reader as a saved record gives it
#   unsaved  an interface of the model, `_Unsaved`, holds the same readers
#            with the nil, and `new` gives the class and that interface
#
# A value of the plain class then reads as a saved record, and a record
# that may not be saved yet has a type of its own. The code that can run
# before the row is written reads self as that type, by a note in the
# checked files (unsaved_code.rb). What is left is a premise, not a
# fact: an instance method that this code does not reach runs on a saved
# record, and a record from `new` is saved before it is handed over as
# the plain class.
#
# The pipeline checks an application with the signatures as written,
# with the classes alone, and with the whole second text, and tells the
# errors apart by what the checker itself says:
#
#   first      the errors of the second text: the ones to fix
#   unsaved    those of them that the classes alone do not give: a record
#              that may not be saved yet gives the nil there for real
#   second     the errors of the signatures as written that the second
#              text does not have at the same place: they pass by the
#              premise
#   uncovered  the errors of the second text that the signatures as
#              written do not show
#
# No rule here says which error is about a nil. The checker decides, with
# its own flow typing, for receivers, arguments, and locals alike.
#
# Boundary: this file reads and writes signature text. It knows no gem
# and no application, and it runs no checker: `groups` takes the errors
# of the runs that the pipeline made.

require "rbs"
require "set"

module Pipeline
  module SavedWorld
    # The text of the saved world, the readers that were written anew,
    # and the readers that were left as they are, each with the reason.
    World = Struct.new(:text, :written, :left, keyword_init: true)

    # The interface of a model that holds its readers as a record gives
    # them that may not be saved yet.
    UNSAVED = "_Unsaved"

    # The second text: the saved world with the unsaved type of each model.
    # `owners` are the models that have the interface, `constructed` those
    # of them whose `new` gives it, and `left` the models that were left
    # without one or the other, each with the reason. `above` gives the
    # superclass of each class of the text.
    Unsaved = Struct.new(:text, :owners, :constructed, :left, :above, keyword_init: true) do
      # The type of a record of the class that may not be saved yet, or nil
      # where neither the class nor a class above it has such a reader. A
      # class takes the interface of the nearest class above it: it has the
      # readers of that class.
      def type_of(owner) = holder(owner)&.then { "#{owner} & #{_1}::#{UNSAVED}" }

      # The nearest class, from the class upward, that has the interface.
      def holder(owner)
        seen = []
        while owner && !seen.include?(owner)
          return owner if owners.include?(owner)
          seen << owner
          owner = above[owner]
        end
      end
    end

    # `readers` are rows of `owner`, `reader`, `written`, and `gives`
    # (Contracts::Stages#saved_readers). A reader is written anew only where the
    # signatures declare it once, with no parameter, and with the type
    # the contract named: a later stage that gave the reader another type
    # says something else about it, and only that stage knows what a
    # saved record gives then.
    def self.of(text, readers)
      return World.new(text:, written: [], left: []) if readers.empty?
      _, _, declarations = RBS::Parser.parse_signature(text)
      declared = Hash.new { |hash, key| hash[key] = [] }
      each_reader(declarations, "") { |owner, member| declared[[owner, member.name.to_s]] << member }
      edits = []
      written, left = readers.partition do |row|
        members = declared[[row.fetch(:owner), row.fetch(:reader)]]
        returned = members.one? ? plain_return(members.first) : nil
        reason = if members.empty? then "no reader is declared"
        elsif !members.one? then "the reader is declared #{members.size} times"
        elsif returned.nil? then "the reader takes a parameter or has more than one overload"
        elsif returned.to_s != row.fetch(:written) then "the reader is written as #{returned}"
        end
        row[:left] = reason if reason
        edits << [returned.location, enclosed(row.fetch(:gives), returned)] unless reason
        reason.nil?
      end
      saved = text.dup
      edits.sort_by { -_1.first.start_pos }.each { |location, type| saved[location.start_pos...location.end_pos] = type }
      RBS::Parser.parse_signature(saved)
      World.new(text: saved, written:, left:)
    end

    # The saved world with a type for the record that may not be saved yet.
    # Each model with a reader that `of` wrote anew gets an interface that
    # holds those readers as they were written, and includes the interface
    # of the nearest class above it that has one. Its `new` takes what its
    # `initialize` takes and gives the class and the interface: in such an
    # intersection the checker reads a method from the last member that has
    # it, so the readers of the interface answer and every other method is
    # the class's own.
    #
    # `new` is written only where the text itself settles what it takes: a
    # class of the chain above the model declares one `initialize`, and
    # nothing before it in the chain declares `new` or mixes in a module
    # that the text does not declare without an `initialize`. A model that
    # is left keeps its `new`, which gives the plain class.
    def self.unsaved(world)
      readers = world.written.group_by { _1.fetch(:owner) }
      return Unsaved.new(text: world.text, owners: [], constructed: [], left: [], above: {}) if readers.empty?
      _, _, declarations = RBS::Parser.parse_signature(world.text)
      declared = Hash.new { |hash, key| hash[key] = [] }
      each_declaration(declarations, "") { |name, declaration| declared[name] << declaration }
      above = declared.to_h { |name, parts| [name, parts.filter_map { _1.super_class&.name&.to_s if _1.is_a?(RBS::AST::Declarations::Class) }.first] }.compact
      left = []
      owners = readers.keys.reject do |owner|
        taken = declared.key?("#{owner}::#{UNSAVED}")
        left << { owner:, left: "the signatures declare #{owner}::#{UNSAVED}" } if taken
        taken
      end
      form = Unsaved.new(owners:, above:, left:)
      interfaces = owners.map do |owner|
        upper = form.holder(above[owner])
        lines = readers.fetch(owner).map { "  def #{_1.fetch(:reader)}: () -> #{closed(_1.fetch(:written))}\n" }
        "interface #{owner}::#{UNSAVED}\n#{"  include #{upper}::#{UNSAVED}\n" if upper}#{lines.join}end\n"
      end
      constructors = owners.filter_map do |owner|
        taken = constructor(declared, above, owner)
        if taken.is_a?(String)
          left << { owner:, left: "new: #{taken}" }
          next
        end
        [owner, "class #{owner}\n  def self.new: #{taken.map { "#{_1}(instance & #{owner}::#{UNSAVED})" }.join("\n                | ")}\nend\n"]
      end
      form.constructed = constructors.map(&:first)
      form.text = "#{world.text}#{"\n" unless world.text.end_with?("\n")}#{interfaces.join}#{constructors.map(&:last).join}"
      RBS::Parser.parse_signature(form.text)
      form
    end

    # The groups of the errors of one application, from the diagnostics of
    # the signatures as written (`kept`) and of the second text (`saved`),
    # each a row with `path`, `line`, `column`, `id`, and `severity`.
    # `uncovered` are the errors that only the second text has: the checker
    # stops at the first refusal of an expression, so the nil hid them.
    # With `plain`, the diagnostics of the classes alone, `unsaved` are the
    # errors of the second text that the classes alone do not give: only
    # the unsaved type gives them.
    def self.groups(kept, saved, plain = nil)
      at = ->(row) { row.values_at(:path, :line, :column, :id) }
      errors = ->(rows) { rows.select { _1.fetch(:severity).to_s == "error" }.uniq }
      first = errors.(saved)
      held = first.to_set(&at)
      known = errors.(kept).to_set(&at)
      groups = { first:, second: errors.(kept).reject { held.include?(at.(_1)) }, uncovered: first.reject { known.include?(at.(_1)) } }
      return groups unless plain
      alone = errors.(plain).to_set(&at)
      groups.merge(unsaved: first.reject { alone.include?(at.(_1)) })
    end

    class << self
      private

      # Each class, module, and interface, with its absolute name. A nested
      # declaration is named from the one around it.
      def each_declaration(declarations, outer, &block)
        declarations.each do |declaration|
          next unless [RBS::AST::Declarations::Class, RBS::AST::Declarations::Module, RBS::AST::Declarations::Interface].any? { declaration.is_a?(_1) }
          name = declaration.name.to_s
          owner = name.start_with?("::") ? name : "#{outer}::#{name}"
          block.call(owner, declaration)
          each_declaration(declaration.members, owner, &block) unless declaration.is_a?(RBS::AST::Declarations::Interface)
        end
      end

      # Each instance method of each class and module, with the absolute
      # name of its owner.
      def each_reader(declarations, outer, &block)
        each_declaration(declarations, outer) do |owner, declaration|
          next if declaration.is_a?(RBS::AST::Declarations::Interface)
          declaration.members.each do |member|
            block.call(owner, member) if member.is_a?(RBS::AST::Members::MethodDefinition) && member.kind == :instance
          end
        end
      end

      # What `new` of the class takes, as the text of each overload of its
      # `initialize` up to the return type, or the reason why the text does
      # not settle it. The chain is the class and the classes above it, in
      # the order Ruby looks a method up.
      def constructor(declared, above, owner)
        chain = [owner]
        chain << above[chain.last] while above[chain.last] && !chain.include?(above[chain.last])
        chain.each do |name|
          return "#{name} is declared outside the signatures" unless declared.key?(name)
          members = declared.fetch(name).flat_map(&:members)
          methods = members.grep(RBS::AST::Members::MethodDefinition)
          return "#{name} declares new" if methods.any? { _1.name == :new && _1.kind != :instance }
          mixed = members.select { _1.is_a?(RBS::AST::Members::Include) || _1.is_a?(RBS::AST::Members::Prepend) }.map { _1.name.to_s }
          mixed.each do |mixin|
            return "#{name} mixes in #{mixin}, which is declared outside the signatures" unless declared.key?(mixin)
            return "#{mixin}, mixed into #{name}, declares initialize" if declared.fetch(mixin).flat_map(&:members).any? { initializer?(_1) }
          end
          found = methods.select { initializer?(_1) }
          next if found.empty?
          return "#{name} declares initialize #{found.size} times" unless found.one?
          return "the initialize of #{name} adds to overloads that the text does not show" if found.first.overloading?
          return found.first.overloads.map do |overload|
            type = overload.method_type
            returned = type.type.return_type.location or return "the initialize of #{name} has no place for its return type"
            type.location.source[0...(returned.start_pos - type.location.start_pos)]
          end
        end
        "no class above #{owner} declares initialize"
      end

      def initializer?(member) = member.is_a?(RBS::AST::Members::MethodDefinition) && member.name == :initialize && member.kind != :singleton

      # The type as the return type of a method: a bare `|` there ends the
      # overload, so a union brings parentheses.
      def closed(type)
        [RBS::Types::Union, RBS::Types::Intersection].any? { RBS::Parser.parse_type(type).is_a?(_1) } ? "(#{type})" : type
      end

      # The type as it stands in the place of another. The text of a union
      # stands between parentheses that are not part of it, and a method
      # type ends at a bare `|`. So a union that takes the place of a
      # type with no such parentheses brings its own.
      def enclosed(type, replaced)
        open = [RBS::Types::Union, RBS::Types::Intersection]
        open.any? { RBS::Parser.parse_type(type).is_a?(_1) } && open.none? { replaced.is_a?(_1) } ? "(#{type})" : type
      end

      # The return type of a method that is written as one overload with
      # no parameter, no block, and no type parameter, or nil.
      def plain_return(member)
        return unless member.overloads.one? && !member.overloading?
        type = member.overloads.first.method_type
        function = type.type
        return unless type.type_params.empty? && type.block.nil? && function.is_a?(RBS::Types::Function)
        function.return_type if function.each_param.none?
      end
    end
  end
end

# frozen_string_literal: true
# rbs_inline: enabled

require_relative "diagnosis"
require_relative "registry"
require_relative "signatures"
require_relative "workspace"

module Sigfactory
  # A call as the checker typed it. The query report selects only
  # Active Record queries. The root report takes all sends. receiver is Steep's type of the
  # receiver, with self resolved, such as singleton(::Order) or untyped;
  # text is the receiver as written, on one line, or self when the call
  # names none; origin says where an untyped receiver's type was lost, and
  # is nil when the receiver is typed.
  Query = Data.define(
    :path, #: String
    :line, #: Integer
    :column, #: Integer
    :method, #: String
    :receiver, #: String
    :text, #: String
    :origin #: Origin?
  )

  # Where an untyped receiver's type is lost: the receiver itself, or the
  # receiver its chain of calls starts from. kind is what the syntax says
  # it is: instance_variable, parameter, block_parameter,
  # untyped_receiver_block_parameter, local_variable, call, constant,
  # self, or expression. owner is the type of self for an instance
  # variable, the method for a parameter, the method Steep called for a
  # call or for the call a block is passed to, as Steep spells them, and
  # the name of that call when its receiver is untyped; nil when Steep
  # does not say. declared is

  # the signature files that declare the instance variable or the
  # parameter's method, empty when none does; nil when Steep does not say.
  # calls are the names of the methods the code around a variable calls on
  # it directly, in the order written: within its method for a parameter
  # or a local variable, within the instance methods of its class in the
  # same file for an instance variable, which in a test include the blocks
  # of test, setup, and teardown. They are empty for anything else,
  # and for a variable bound more than once there, which can hold two
  # values.
  Origin = Data.define(
    :kind, #: String
    :name, #: String
    :owner, #: String?
    :declared, #: Array[String]?
    :calls #: Array[String]
  )

  # The query calls sigfactory could not check, and why, as far as that can
  # be said for sure. A call is checked when Steep types its receiver as a
  # model, its relation, or its association proxy, and not checked when
  # Steep types it untyped; a receiver of any other type is not a query on
  # a model. Pure: Project's queries and the facts in, a report out.
  module Unchecked
    # What each kind of origin says, by the kind sigfactory gives it. A kind
    # with no sentence says only that the receiver is untyped.
    REASONS = {
      "undeclared_instance_variable" => "%{owner} declares no type for %{name}",
      "instance_variable" => "%{name} is an instance variable",
      "unsigned_parameter" => "%{name} is a parameter of %{owner}, which has no signature",
      "skeleton_parameter" => "%{name} is a parameter of %{owner}, and sigfactory's skeleton leaves it untyped",
      "parameter" => "%{name} is a parameter of %{owner}",
      "local_variable" => "%{name} is a local variable",
      "block_parameter" => "%{name} is a parameter of the block of %{owner}, which yields it untyped",
      "untyped_receiver_block_parameter" => "%{name} is a parameter of the block of %{owner}, called on an untyped receiver",

      "untyped_return" => "%{owner} returns untyped",
      "call" => "it is the result of a call to %{name}"
    }.freeze #: Hash[String, String]

    # Past this many models, a list of the models that answer the calls
    # narrows nothing down.
    MOST_MODELS = 3 #: Integer

    # One call sigfactory could not check. kind is a key of REASONS, or
    # constant, self, or expression. calls are the origin's, nil when it
    # has none; models are the models whose records answer every one of
    # them, by the facts, nil unless there are one to MOST_MODELS of them.
    Entry = Data.define(
      :path, #: String
      :line, #: Integer
      :column, #: Integer
      :method, #: String
      :receiver, #: String
      :kind, #: String
      :name, #: String
      :owner, #: String?
      :calls, #: Array[String]?
      :models #: Array[String]?
    )

    class Entry
      #: () -> String
      def to_s
        reason = REASONS[kind]
        line = "#{path}:#{self.line}:#{column}: #{method} is not checked: #{receiver} is untyped"
        line = "#{line}; #{format(reason, name: name, owner: owner)}" if reason
        (found = answering) ? "#{line}; #{found}" : line
      end

      #: () -> Hash[Symbol, untyped]
      def to_h = super.compact

      # Which models answer what the code calls on the receiver's origin.
      # It is said of the models, not of the value: the value could be
      # anything else that answers the same names.
      #: () -> String?
      def answering
        found = models or return
        names = Unchecked.listed(calls || [])
        found.size == 1 ? "#{found.first} is the only model that answers #{names}" : "#{Unchecked.listed(found)} answer #{names}"
      end
    end

    # A count measures where a receiver chain lost its type. A type written
    # there may still leave later calls unchecked. A local with no known
    # binding stays at its own place, even if another has the same name.
    Root = Data.define(
      :root, #: String
      :kind, #: String
      :reason, #: String
      :fix, #: String
      :count #: Integer
    )

    # @rbs queries: Array[Query]
    #: (Array[Query]) -> Array[Root]
    def self.roots(queries)
      counts = Hash.new(0) #: Hash[[String, String, String, String], Integer]
      queries.each do |query|
        origin = query.origin or next
        owner = origin.owner&.gsub(/(?<![\w:])::/, "")
        name = origin.name
        category = kind(origin)
        root = "#{query.path}:#{query.line}:#{query.column} #{name}"
        fix = "trace the value at this call to its declaration"
        if owner
          case origin.kind
          when "call"
            root = owner
            fix = "give the method a return type in sig/"
          when "parameter"
            root = "#{owner} (#{name})"
            fix = "give the parameter a type in sig/"
          when "instance_variable"
            root = "#{owner} #{name}"
            fix = "declare the variable in sig/"
          end
        end
        pattern = REASONS.fetch(category) { "the checker has no type for this receiver" }
        reason = format(pattern, name:, owner:)
        counts[[root, category, reason, fix]] += 1
      end
      counts.map { |(root, category, reason, fix), count| Root.new(root:, kind: category, reason:, fix:, count:) }
            .sort_by { [-_1.count, _1.root, _1.kind] }
    end

    # checked counts the calls sigfactory checks; entries are the ones it
    # could not, in the order of the queries.
    Report = Data.define(
      :checked, #: Integer
      :entries #: Array[Entry]
    )

    class Report
      #: () -> String
      def summary = "checked #{checked} of #{checked + entries.size} query calls"
    end

    # @rbs queries: Array[Query]
    # @rbs facts: Facts
    #: (Array[Query], Facts) -> Report
    def self.of(queries, facts)
      untyped, typed = queries.partition { _1.receiver == "untyped" }
      checked = typed.count { Diagnosis.receiver_of(_1.receiver, facts) }
      Report.new(checked: checked, entries: untyped.map { entry(_1, facts) })
    end

    # @rbs query: Query
    # @rbs facts: Facts
    #: (Query, Facts) -> Entry
    def self.entry(query, facts)
      origin = query.origin || Origin.new(kind: "expression", name: query.text, owner: nil, declared: nil, calls: [])
      owner = origin.owner&.gsub(/(?<![\w:])::/, "")
      # A query a record does not answer, such as order, says the variable
      # holds a class or a relation, which what records answer says nothing
      # of: LineItem's association order is not the query.
      relation = origin.calls.any? { Registry::BY_NAME.key?(_1) && !Registry.find(_1, :record) }
      models = relation ? [] : answering(origin.calls, facts) #: Array[String]
      Entry.new(path: query.path, line: query.line, column: query.column, method: query.method, receiver: query.text,
                kind: kind(origin), name: origin.name, owner: owner, calls: origin.calls.empty? ? nil : origin.calls,
                models: models.size.between?(1, MOST_MODELS) ? models : nil)
    end

    # The models whose records answer every name, by name. A model answers
    # a name its facts give it: an attribute, an alias, or an association,
    # with the methods Rails defines for each; an enum's predicate and bang
    # method; an accessor; and the public instance methods that it, its
    # superclasses, and the modules they include define or are generated.
    # A name only Active Record gives every model, such as save, is in no
    # model's facts, so no model answers it: the list can only be short of
    # a model that answers, never hold one that does not.
    # @rbs names: Array[String]
    # @rbs facts: Facts
    #: (Array[String], Facts) -> Array[String]
    def self.answering(names, facts)
      return [] if names.empty?

      facts.models.select { |model| (names - answered(model, facts)).empty? }.map(&:name).sort
    end

    # @rbs model: Facts::Model
    # @rbs facts: Facts
    # @rbs seen: Set[String]
    #: (Facts::Model, Facts, ?Set[String]) -> Array[String]
    def self.answered(model, facts, seen = Set.new)
      return [] unless seen.add?(model.name)

      attributes = [*model.attributes, *model.virtual_attributes].map(&:name) + model.aliases.keys
      names = attributes.flat_map { |name| Signatures::ATTRIBUTE_METHODS.map { format(_1.first, name) } }
      names += model.associations.flat_map { association_methods(_1) }
      names += model.enums.select(&:instance_methods).flat_map do |enum|
        enum.values.flat_map { ["#{Signatures.enum_method(enum, _1)}?", "#{Signatures.enum_method(enum, _1)}!"] }
      end
      names += model.accessors + public_instance(model.generated_methods)
      names += namespaces(model.name, facts, Set.new).flat_map { public_instance(_1.defined_methods + _1.generated_methods) }
      parent = facts.model(model.superclass)
      parent ? names + answered(parent, facts, seen) : names
    end

    # @rbs association: Facts::Association
    #: (Facts::Association) -> Array[String]
    def self.association_methods(association)
      table =
        if association.collection then Signatures::COLLECTION_METHODS
        elsif association.macro == "belongs_to" then Signatures::SINGULAR_METHODS + Signatures::BELONGS_TO_METHODS
        else Signatures::SINGULAR_METHODS
        end
      names = table.map { format(_1.first, association.name) }
      ids = association.ids
      ids ? names + [ids, "#{ids}="] : names
    end

    # The class or module of the name, its superclasses, and the modules
    # each includes, as far as the facts hold them.
    # @rbs name: String
    # @rbs facts: Facts
    # @rbs seen: Set[String]
    #: (String, Facts, Set[String]) -> Array[Facts::Namespace]
    def self.namespaces(name, facts, seen)
      namespace = facts.namespace(name)
      return [] unless namespace && seen.add?(name)

      above = [*namespace.includes, namespace.superclass].compact.flat_map { namespaces(_1, facts, seen) }
      [namespace, *above]
    end

    # @rbs methods: Array[Facts::Method]
    #: (Array[Facts::Method]) -> Array[String]
    def self.public_instance(methods) = methods.select { !_1.singleton && _1.visibility == "public" }.map(&:name)

    # Names as a sentence lists them: a, a and b, or a, b, and c.
    # @rbs names: Array[String]
    #: (Array[String]) -> String
    def self.listed(names)
      return names.join(" and ") if names.size <= 2

      *first, last = names
      "#{first.join(", ")}, and #{last}"
    end

    # What can be said for sure of an origin. An instance variable is
    # undeclared only when Steep says no type is declared for it, and a
    # parameter's method has a skeleton only when sigfactory's signatures
    # alone declare it.
    # @rbs origin: Origin
    #: (Origin) -> String
    def self.kind(origin)
      declared = origin.declared
      case origin.kind
      when "instance_variable"
        origin.owner && declared&.empty? ? "undeclared_instance_variable" : "instance_variable"
      when "parameter"
        if origin.owner.nil? || declared.nil? then "local_variable"
        elsif declared.empty? then "unsigned_parameter"
        elsif declared.all? { _1.start_with?("#{Workspace::SIGNATURES}/") } then "skeleton_parameter"
        else "parameter"
        end
      when "call" then origin.owner ? "untyped_return" : "call"
      else origin.kind
      end
    end
  end
end

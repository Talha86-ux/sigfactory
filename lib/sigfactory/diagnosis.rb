# frozen_string_literal: true
# rbs_inline: enabled

require "did_you_mean"
require_relative "facts"
require_relative "registry"
require_relative "signatures"

module Sigfactory
  # One diagnostic as `sigfactory check` prints it. model, kind, name, and
  # suggestion are set when Diagnosis rewrote Steep's words.
  Diagnostic = Data.define(
    :path, #: String
    :line, #: Integer
    :column, #: Integer
    :severity, #: String
    :id, #: String
    :message, #: String
    :model, #: String?
    :kind, #: String?
    :name, #: String?
    :suggestion #: String?
  )

  class Diagnostic
    #: () -> String
    def to_s = "#{path}:#{line}:#{column}: [#{severity}] #{message}"

    #: () -> Hash[Symbol, untyped]
    def to_h = super.compact
  end

  # A call to a registry method that Steep refused, as Steep typed it.
  # receiver is Steep's type of the receiver, such as singleton(::Order).
  Call = Data.define(
    :method, #: String
    :receiver, #: String
    :arguments #: Array[Argument]
  )

  # One argument of a call. keyword is the key of a keyword argument, symbol
  # the name of a symbol literal; type is Steep's type of the value; at is
  # where the key or the symbol is, and value_at where the value is.
  Argument = Data.define(
    :keyword, #: String?
    :symbol, #: String?
    :type, #: String
    :at, #: [Integer, Integer]
    :value_at #: [Integer, Integer]
  )

  # Says in the model's words why Steep refused a call to a registry method:
  # a name the model does not have, or a value of a type the column does not
  # take. It reads the call and the facts only, and returns nil when the
  # facts do not explain the refusal, so Steep's own words stand.
  module Diagnosis
    # A rewritten diagnostic's place, words, and what it names.
    Explained = Data.define(
      :at, #: [Integer, Integer]
      :message, #: String
      :model, #: String
      :kind, #: String
      :name, #: String
      :suggestion #: String?
    )

    # A model with the interface of its records that may not be saved, as
    # the checker prints it inside another type and on its own.
    UNSAVED = /(::[\w:]+) & \1::_Unsaved/ #: Regexp
    UNSAVED_GROUP = /\(#{UNSAVED.source}\)/ #: Regexp

    RECEIVERS = {
      "ActiveRecord_Relation" => :relation,
      "ActiveRecord_Associations_CollectionProxy" => :proxy,
      "_WhereChain" => :where_chain
    }.freeze #: Hash[String, Symbol]

    # @rbs diagnostic: Diagnostic
    # @rbs call: Call
    # @rbs facts: Facts
    #: (Diagnostic, Call, Facts) -> Diagnostic
    def self.rewrite(diagnostic, call, facts)
      explained = explain(call, facts) or return diagnostic
      line, column = explained.at
      diagnostic.with(
        line: line, column: column, message: explained.message,
        model: explained.model, kind: explained.kind, name: explained.name, suggestion: explained.suggestion
      )
    end

    # @rbs call: Call
    # @rbs facts: Facts
    #: (Call, Facts) -> Explained?
    def self.explain(call, facts)
      model, receiver = receiver_of(call.receiver, facts)
      return nil unless model && receiver

      entry = Registry.find(call.method, receiver) or return nil
      case entry.kind
      when :conditions
        missing_column(model, call.arguments.select(&:keyword), Signatures.conditions(model, facts).keys) ||
          wrong_type(model, call.arguments, Signatures.conditions(model, facts).keys, query: true)
      when :attributes
        missing_column(model, call.arguments.select(&:keyword), Signatures.assignments(model).keys) ||
          wrong_type(model, call.arguments, Signatures.assignments(model).keys, query: false)
      when :columns
        missing_column(model, call.arguments.select { _1.symbol || _1.keyword }, Signatures.queried(model).map(&:name))
      when :column_values
        names = Signatures.column_values(model, facts).keys
        missing_column(model, call.arguments.select(&:keyword), names) || wrong_type(model, call.arguments, names, query: false)
      when :column, :attribute
        missing_column(model, call.arguments.first(1).select(&:symbol), Signatures.names(model, entry.kind))
      when :calculation
        missing_column(model, call.arguments.drop(1).select(&:symbol), Signatures.queried(model).map(&:name))
      when :associations, :association_names
        missing_association(model, call.arguments.select(&:symbol))
      end
    end

    # The model and the role of a receiver type: singleton(::Order) is the
    # class, ::Order::ActiveRecord_Relation a relation, ::Order a record.
    # Of a type that is several at once, such as a proxy with the modules
    # it extends or a where chain, the first that names a model.
    # @rbs type: String
    # @rbs facts: Facts
    #: (String, Facts) -> [Facts::Model, Symbol]?
    def self.receiver_of(type, facts)
      name = type.delete_suffix("?")
      name = name[1...-1].to_s if name.start_with?("(") && name.end_with?(")")
      parts = name.split(" & ")
      return parts.lazy.filter_map { receiver_of(_1, facts) }.first if parts.size > 1

      role = :record
      if (inner = name[/\Asingleton\((.+)\)\z/, 1])
        name = inner
        role = :class
      end
      parts = name.delete_prefix("::").split("::")
      if (proxy_role = RECEIVERS[parts.last.to_s]) && role == :record
        parts.pop
        role = proxy_role
      end
      model = facts.model(parts.join("::")) or return nil
      [model, role]
    end

    # @rbs model: Facts::Model
    # @rbs arguments: Array[Argument]
    # @rbs names: Array[String]
    #: (Facts::Model, Array[Argument], Array[String]) -> Explained?
    def self.missing_column(model, arguments, names)
      argument = arguments.find { !names.include?(_1.keyword || _1.symbol) } or return nil
      name = (argument.keyword || argument.symbol).to_s
      suggestion = suggest(name, names)
      # A condition or an assignment also takes an association, and a name
      # closest to one was meant as one.
      columns = model.attributes.map(&:name)
      if suggestion && !columns.include?(suggestion) && model.associations.any? { _1.name == suggestion }
        return no_association(model, argument, name, suggestion)
      end

      message = "#{model.name} has no column #{name}.#{suggestion && " Did you mean #{suggestion}?"} (columns: #{columns.join(", ")})"
      Explained.new(at: argument.at, message: message, model: model.name, kind: "missing_column", name: name, suggestion: suggestion)
    end

    # @rbs model: Facts::Model
    # @rbs arguments: Array[Argument]
    #: (Facts::Model, Array[Argument]) -> Explained?
    def self.missing_association(model, arguments)
      names = model.associations.map(&:name)
      argument = arguments.find { !names.include?(_1.symbol) } or return nil
      name = argument.symbol.to_s
      no_association(model, argument, name, suggest(name, names))
    end

    # @rbs model: Facts::Model
    # @rbs argument: Argument
    # @rbs name: String
    # @rbs suggestion: String?
    #: (Facts::Model, Argument, String, String?) -> Explained
    def self.no_association(model, argument, name, suggestion)
      names = model.associations.map(&:name)
      listed = names.empty? ? "none" : names.join(", ")
      message = "#{model.name} has no association #{name}.#{suggestion && " Did you mean #{suggestion}?"} (associations: #{listed})"
      Explained.new(at: argument.at, message: message, model: model.name, kind: "missing_association", name: name, suggestion: suggestion)
    end

    # The one keyword whose value is of a type its column or association does
    # not take. With none, or more than one, the refusal is not named here.
    # @rbs model: Facts::Model
    # @rbs arguments: Array[Argument]
    # @rbs names: Array[String]
    # @rbs query: bool
    #: (Facts::Model, Array[Argument], Array[String], query: bool) -> Explained?
    def self.wrong_type(model, arguments, names, query:)
      wrong = arguments.filter_map do |argument|
        name = argument.keyword
        next unless name && names.include?(name)

        accepted = accepted(model, name) or next
        argument unless fits?(argument.type, accepted, query: query)
      end
      return nil unless wrong.size == 1

      argument = wrong.fetch(0)
      name = argument.keyword.to_s
      accepted = accepted(model, name) || []
      message = "#{model.name}.#{name} takes #{listing(accepted.map { plain(_1) })}, not #{plain(argument.type)}."
      Explained.new(at: argument.value_at, message: message, model: model.name, kind: "wrong_type", name: name, suggestion: nil)
    end

    # The types a column's writes or a typed belongs_to name, or nil when
    # the keyword is untyped.
    # @rbs model: Facts::Model
    # @rbs name: String
    #: (Facts::Model, String) -> Array[String]?
    def self.accepted(model, name)
      attributes = model.attributes + model.virtual_attributes
      if (attribute = (attributes + Signatures.aliased(model, attributes)).find { _1.name == name })
        attribute.writes&.then { members(_1) }
      elsif (association = model.associations.find { _1.name == name && _1.macro == "belongs_to" })
        association.model&.then { ["::#{_1}"] }
      end
    end

    # Whether every member of Steep's type is one the keyword takes. A query
    # condition also takes nil, an array, and a range of them.
    # @rbs type: String
    # @rbs accepted: Array[String]
    # @rbs query: bool
    #: (String, Array[String], query: bool) -> bool
    def self.fits?(type, accepted, query:)
      members(saved(type)).all? do |member|
        if %w[untyped nil bot].include?(member) || accepted.include?(member)
          true
        elsif (inner = member[/\A::(?:Array|Range)\[(.+)\]\z/, 1])
          query && fits?(inner, accepted, query: query)
        elsif member == "bool"
          accepted.include?("bool")
        elsif member.match?(/\A(true|false)\z/)
          accepted.include?("bool")
        elsif member.start_with?('"')
          accepted.include?("::String")
        elsif member.start_with?(":")
          accepted.include?("::Symbol")
        elsif member.match?(/\A-?\d+\z/)
          accepted.include?("::Integer")
        elsif (model = member[/\A(::.+)::ActiveRecord_(?:Relation|Associations_CollectionProxy)\z/, 1])
          query && accepted.include?(model)
        else
          false
        end
      end
    end

    # The members of a union, outside any brackets or parentheses, each
    # without the parentheses around it.
    # @rbs type: String
    #: (String) -> Array[String]
    def self.members(type)
      parts = [] #: Array[String]
      depth = 0
      current = +""
      type.each_char do |char|
        depth += 1 if "([{".include?(char)
        depth -= 1 if ")]}".include?(char)
        if char == "|" && depth.zero?
          parts << current.strip
          current = +""
        else
          current << char
        end
      end
      parts << current.strip
      parts.flat_map do |part|
        if part.end_with?("?") && !part.start_with?('"')
          [*members(part.delete_suffix("?")), "nil"]
        elsif part.start_with?("(") && part.end_with?(")") && balanced?(part[1...-1].to_s)
          members(part[1...-1].to_s)
        else
          [part]
        end
      end
    end

    # @rbs text: String
    #: (String) -> bool
    def self.balanced?(text)
      depth = 0
      text.each_char do |char|
        depth += 1 if char == "("
        depth -= 1 if char == ")"
        return false if depth.negative?
      end
      depth.zero?
    end

    # @rbs type: String
    #: (String) -> String
    def self.plain(type) = saved(type).gsub(/(?<![\w:])::/, "")

    # A record whose row may not be written yet, read as its model. A
    # keyword takes it wherever it takes the model, and a sentence about
    # what a keyword takes names the model alone.
    # @rbs type: String
    #: (String) -> String
    def self.saved(type) = type.gsub(UNSAVED_GROUP, '\1').gsub(UNSAVED, '\1')

    # @rbs items: Array[String]
    #: (Array[String]) -> String
    def self.listing(items)
      case items.size
      when 0 then "nothing"
      when 1 then items.fetch(0)
      when 2 then items.join(" or ")
      else "#{items[0...-1].to_a.join(", ")}, or #{items.last}"
      end
    end

    # @rbs name: String
    # @rbs names: Array[String]
    #: (String, Array[String]) -> String?
    def self.suggest(name, names) = DidYouMean::SpellChecker.new(dictionary: names).correct(name).first
  end
end

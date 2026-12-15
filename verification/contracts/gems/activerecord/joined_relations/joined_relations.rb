# frozen_string_literal: true

# The contract of joins and includes by association name on a model, its
# relation, and its collection: an inner join keeps the model's query, a
# left join on a resolved association gives the relation after a left
# join, where the other table's id may be nil, and includes keeps the
# model's query. A collection takes the class's joins, and the other
# query methods untyped, each where the conformance saw it there.
# README.md beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets. It says the left join's arms
# (`left_arms`), which the stage reads for the relation after a left
# join and the pluck contract for its pluck.
#
# Boundary: this file reads each sheet's associations, the table and id
# column of the other models, and the class methods the model's own body
# defines. It loads no gem; joined_relations_conformance.rb joins on the
# bundle's own Active Record.

require "rbs"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"
require_relative "../../../../web/portable_application"

module Contracts
  class JoinedRelations < Contract
    about "joins, left_joins, and includes by association name keep the model's query, except a left join on a resolved association, which gives the relation after a left join, where the other table's id may be nil; a collection takes the class's joins and the other query methods untyped where the conformance saw them."
    # It reads the associations, which stand whole on each sheet when the
    # members come.
    after "model_members"

    stands_on "activerecord",
      "lib/active_record/relation/query_methods.rb" => [["spawn.includes!(*args)", "spawn._includes!(args)"],
        "def joins(*args)", "def left_outer_joins(*args)", "alias :left_joins :left_outer_joins", "def distinct(value = true)"]
    at_run_time "args", :argument
    # It joins, left joins, and calls each query method on a collection on
    # tables of its own in memory.
    observed_by "joined_relations_conformance"
    assumes "Ordinary Active Record joins and preloading, with no custom joins on the relation",
      "A model that defines joins on its class keeps its own"

    # The joins and the query methods of a collection the conformance
    # tries, and the joins among them, which the class types.
    COLLECTION_QUERIES = %i[includes eager_load preload joins left_joins left_outer_joins group regroup reorder reselect].freeze
    JOIN_METHODS = %i[joins left_joins left_outer_joins].freeze
    # What the conformance must have seen for the joins to stand.
    SEEN = %i[inner left outer alias_method distinct orphan_pluck cached fresh string_join].to_h { [_1, true] }.freeze

    def self.on_class(members) = members.gsub(/^  def /, "  def self.")

    # A left join can miss the other table, so that table's id in pluck is
    # nil even when the column itself is required. An inner join drops the
    # row instead. The association reader stays nilable either way.
    def self.left_pluck_arms(model, models)
      model.fetch(:associations).filter_map do |edge|
        next unless edge[:target] && edge[:name].to_s.match?(PortableSchema::IDENT)
        other = models[edge[:target]]
        table = other && other[:table].to_s
        next unless table.match?(PortableSchema::IDENT)
        column = other.fetch(:columns).find { _1[:name] == "id" && _1[:type] }
        next unless column
        type = column[:type].to_s.end_with?("?") ? column[:type] : "(#{column[:type]})?"
        ["#{edge[:name]}", "(\"#{table}.id\") -> ::Array[#{type}]"]
      end.uniq
    end

    # others are the model's other associations, which the contract did not
    # resolve. An inner join on any association keeps the model's rows and
    # their types; a left join on one the contract did not resolve may leave
    # the other table's columns NULL, so it answers untyped. Several
    # associations, or a hash of nested ones, join the same way.
    def self.join_methods(names, target, left, others = [])
      return "" if names.empty?
      union = names.map { ":#{_1}" }.join(" | ")
      argument = names.one? ? union : "(#{union})"
      all = (names + others).uniq.map { ":#{_1}" }.join(" | ")
      rest = others.empty? ? "" : "              | ((#{others.uniq.map { ":#{_1}" }.join(' | ')})) -> %s\n"
      %w[joins left_joins left_outer_joins].map { |method|
        inner = method == "joins"
        returns = inner || !left ? "#{target}::_Query" : "#{target}::_Left"
        loose = inner ? "#{target}::_Query" : "untyped"
        "  def #{method}: (#{argument}) -> #{returns}\n" + format(rest, loose) +
          "              | (::Hash[(#{all}), untyped]) -> #{loose}\n" \
          "              | ((#{all}), (#{all} | ::Hash[(#{all}), untyped]), *(#{all} | ::Hash[(#{all}), untyped])) -> #{loose}\n" \
          "              | (::String, *untyped) -> #{target}::_Query\n"
      }.join
    end

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      seen = page.observed(**SEEN)
      models = sheets.to_h { [_1.name, _1.model] }
      page.note(models: sheets.map { joins(_1, models, seen) })
    end

    # The members of one sheet, and its row of the report.
    def self.joins(sheet, models, seen)
      model, target = sheet.model, sheet.target
      association_names = model.fetch(:associations).filter_map { _1.fetch(:name).to_s if _1[:type] }
      join_names = model.fetch(:associations).filter_map { _1[:name].to_s if _1[:target] && _1[:name].to_s.match?(PortableSchema::IDENT) }
      left_arms = left_pluck_arms(model, models)
      join_others = model.fetch(:associations).filter_map { _1[:name].to_s if !_1[:target] && _1[:name].to_s.match?(PortableSchema::IDENT) } - join_names
      join_text = join_methods(join_names, target, left_arms.any?, join_others)
      class_joins = !sheet.overridden.intersect?(JOIN_METHODS)
      sheet.member(:joins, on_class(join_text), on: %i[model]) if class_joins
      sheet.member(:joins, join_text, on: %i[relation])
      # A collection takes the class's joins where the conformance saw each
      # of them give a relation of the model on a collection.
      collection_joins = !join_text.empty? && class_joins && JOIN_METHODS.all? { seen[_1.to_s] == true }
      sheet.member(:joins, join_text, on: %i[collection]) if collection_joins
      # The class answers the other query methods untyped, so the collection
      # does too, for each one the conformance saw there.
      untyped = (COLLECTION_QUERIES - JOIN_METHODS).select { seen[_1.to_s] == true }.map(&:to_s)
      sheet.member(:query_methods, PortableApplication.untyped(untyped, []), on: %i[collection])
      sheet.member(:distinct, "  def distinct: (?boolish) -> self\n", on: %i[relation left])
      # includes preloads any association the model declares, several at
      # once and nested in a Hash, and keeps the model's rows.
      unless association_names.empty?
        preloads = (association_names + join_others).uniq.map { ":#{_1}" }.join(" | ")
        sheet.member(:includes, "  def includes: ((#{association_names.map { ":#{_1}" }.join(' | ')})) -> #{target}::_Query\n" \
          "              | ((#{preloads} | ::Hash[(#{preloads}), untyped]), *(#{preloads} | ::Hash[(#{preloads}), untyped])) -> #{target}::_Query\n",
          on: %i[relation])
      end
      sheet.found(left_arms:)
      { name: sheet.name, names: join_names, others: join_others, associations: association_names, left: left_arms.any?,
        class_joins: class_joins && !join_text.empty?, collection: !!sheet.facts[:collection], collection_joins:, collection_untyped: untyped,
        joins: left_arms.map { |assoc, arm| { "name" => assoc, "pluck" => arm } } }
    end

    # The joins of one model with a left join, and its collection's joins
    # and query methods where it has them: an inner join and a left join by
    # name, a join by SQL, an unknown name refused, and the other table's
    # id after a left join, which may be nil.
    def self.examples(probe, report)
      models = report.fetch("models")
      if (model = models.find { _1.fetch("class_joins") && _1.fetch("joins").any? })
        owner = "::#{model.fetch('name')}"
        row = model.fetch("joins").first
        column = row.fetch("pluck")[/"([^"]+)"/, 1]
        probe.accepts "#{owner}.joins(:#{row.fetch('name')})", as: "#{owner}::_Query"
        probe.accepts "#{owner}.left_joins(:#{row.fetch('name')})", as: "#{owner}::_Left"
        probe.accepts "#{owner}.joins(\"LEFT OUTER JOIN t ON t.id = t.id\")", as: "#{owner}::_Query"
        probe.refuses "#{owner}.joins(:missing_sigfactory_join)", because: "Ruby::UnresolvedOverloading"
        probe.refuses "#{owner}.left_joins(:#{row.fetch('name')}).pluck(\"#{column}\")", as: "::Array[::String]"
      end
      # On a collection, joins takes the class's association names and
      # nothing else, and a query method the class answers untyped takes
      # anything.
      model = models.find do
        _1.fetch("collection") && _1.fetch("collection_joins") && _1.fetch("joins").any? && _1.fetch("collection_untyped").include?("group")
      end
      return unless model
      owner = "::#{model.fetch('name')}"
      rows = "#{owner}::_Rows"
      name = model.fetch("joins").first.fetch("name")
      probe.accepts "rows.joins(:#{name})", rows:, as: "#{owner}::_Query"
      probe.accepts "rows.group(:id)", rows:, as: "untyped"
      probe.accepts "rows.group", rows:, as: "untyped"
      probe.accepts "rows.group(:missing_sigfactory_column)", rows:, as: "untyped"
      probe.refuses "rows.joins", rows:, because: "Ruby::UnresolvedOverloading"
      probe.refuses "rows.joins(:missing_sigfactory_join)", rows:, because: "Ruby::UnresolvedOverloading"
    end

    # For the class, a relation, and a collection that got joins, Lean
    # decides that the overloads of joins, left_joins, and
    # left_outer_joins are the ones the rule writes for the model's
    # associations; and for a relation, that includes takes the declared
    # associations, then several of all of them, and keeps the query.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        names, others, left = model.values_at("names", "others", "left")
        unless names.empty?
          [[owner, :singleton, model.fetch("class_joins")], ["#{owner}::_Query", :instance, true],
            ["#{owner}::_Rows", :instance, model.fetch("collection") && model.fetch("collection_joins")]].each do |declaration, kind, written|
            next unless written
            JOIN_METHODS.each do |method|
              overloads = signatures.methods(declaration, method, kind:).flat_map(&:overloads).map { decode(lean, owner, _1.method_type) }
              lean.decide "joinsWritten", lean.words(names), lean.words(others), (method == :joins).to_s, left.to_s, lean.list(overloads),
                about: "#{declaration}#{kind == :singleton ? '.' : '#'}#{method} takes the associations by name"
            end
          end
        end
        associations = model.fetch("associations")
        next if associations.empty?
        overloads = signatures.methods("#{owner}::_Query", :includes, kind: :instance).flat_map(&:overloads).map { decode(lean, owner, _1.method_type) }
        lean.decide "includesWritten", lean.words(associations), lean.words(others), lean.list(overloads),
          about: "#{owner}::_Query#includes takes the declared associations and keeps the query"
      end
    end

    class << self
      private

      # One written overload, in the words of the model: its form and what
      # it returns.
      def decode(lean, owner, type)
        function = type.type
        return "(.other, .other)" unless type.type_params.empty? && !type.block && function.optional_positionals.empty? &&
          function.required_keywords.empty? && function.optional_keywords.empty? && !function.rest_keywords
        returned = case function.return_type.to_s
                   when "#{owner}::_Query" then ".query"
                   when "#{owner}::_Left" then ".left"
                   when "untyped" then ".loose"
                   else ".other"
                   end
        "(#{form(lean, function)}, #{returned})"
      end

      def form(lean, function)
        required = function.required_positionals.map(&:type)
        rest = function.rest_positionals&.type
        if required.size == 1 && !rest
          names = symbols(required.first)
          return "(.names #{lean.words(names)})" if names
          hash = hashed(required.first)
          return "(.nested #{lean.words(hash)})" if hash
        elsif required.size == 1 && rest
          return ".sql" if required.first.to_s == "::String" && rest.to_s == "untyped"
          parts = (required + [rest]).map { nested_or_names(_1) }
          return "(.preload #{lean.words(parts.first)})" if parts.uniq.one? && parts.first
        elsif required.size == 2 && rest
          first = symbols(required.first)
          parts = [required.last, rest].map { nested_or_names(_1) }
          return "(.several #{lean.words(first)})" if first && parts.uniq.one? && parts.first == first
        end
        ".other"
      end

      # The names of a union of symbols, or of one symbol.
      def symbols(type)
        types = type.is_a?(RBS::Types::Union) ? type.types : [type]
        names = types.map { _1.literal.to_s if _1.is_a?(RBS::Types::Literal) && _1.literal.is_a?(Symbol) }
        names unless names.include?(nil)
      end

      # The names of ::Hash[(names), untyped].
      def hashed(type)
        return unless type.is_a?(RBS::Types::ClassInstance) && type.name.to_s == "::Hash" && type.args.size == 2 && type.args.last.to_s == "untyped"
        symbols(type.args.first)
      end

      # The names of (names | ::Hash[(names), untyped]), when both list the
      # same names.
      def nested_or_names(type)
        return unless type.is_a?(RBS::Types::Union) && type.types.size >= 2
        names = symbols(RBS::Types::Union.new(types: type.types[0...-1], location: nil))
        names if names && hashed(type.types.last) == names
      end
    end
  end
end

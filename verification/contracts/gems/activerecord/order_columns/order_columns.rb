# frozen_string_literal: true

# The contract of `order` and `last` on a model, its relation, and its
# collection: `order` takes the model's columns as Symbols, as a hash of
# columns to a direction, as an `Arel.sql` literal, and as the plain
# Strings that name a column with a direction, and gives the relation;
# `last` gives a record or nil, and `last(n)` an Array of records.
# README.md beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets. The one declaration it adds
# once, `Arel.sql`, the stage writes after the sheets
# (`sheet.found(after_sheets:)`), since the members name it.
#
# Boundary: this file reads each model's schema columns, its `write`
# table, and the class methods its own body defines. It loads no gem;
# order_columns_conformance.rb runs order and last on the bundle's own
# Active Record.

require_relative "../../../contract"

module Contracts
  class OrderColumns < Contract
    about "order takes the model's columns as Symbols, a hash of columns to a direction, an Arel.sql literal, or a plain String naming a column with a direction, and gives the relation; last gives a record or nil, and last(n) an Array of records."
    # It reads the keys of `write`, which stand whole on each sheet when
    # the members come.
    after "model_members"

    # The symbol and hash forms of order on the relation stand on no line:
    # the contract writes them on every lock. The rest stands on these.
    stands_on "activerecord",
      "lib/active_record/querying.rb" => ["delegate(*QUERYING_METHODS, to: :all)"],
      "lib/active_record/relation/query_methods.rb" => ["def order(*args)", ["spawn.order!(*args)", "spawn._order!(preprocess_order_args(args))"]],
      "lib/active_record/relation/finder_methods.rb" => ["def last(limit = nil)",
        "return find_last(limit) if loaded? || has_limit_or_offset?", "limit ? result.reverse : result.first",
        "limit ? records.last(limit) : records.last"],
      "lib/active_record/associations/collection_proxy.rb" => ["def last(limit = nil)", "load_target if find_from_target?"],
      "lib/arel.rb" => ["def self.sql(sql_string, *positional_binds, retryable: false, **named_binds)",
        "if Arel::Nodes::SqlLiteral === sql_string", "elsif positional_binds.empty? && named_binds.empty?",
        "Arel::Nodes::SqlLiteral.new(sql_string, retryable: retryable)"],
      "lib/arel/nodes/sql_literal.rb" => ["class SqlLiteral < String"],
      part: :finders
    at_run_time "sql_string", :argument
    at_run_time "loaded? || has_limit_or_offset?",
      assumed: "last gives the last record or nil, and last(n) the last n records, on either branch: the conformance runs it on a loaded relation, a limited one, and a plain one"
    at_run_time "find_from_target?",
      assumed: "a collection's last gives what a relation's gives, whether it reads its loaded records or the table: the conformance runs it on a collection whose scope orders it"
    # It runs order and last on a model, a relation, and a collection, on
    # tables of its own in memory.
    observed_by "order_columns_conformance"
    assumes "Ordinary Active Record ordering and last, with no custom order or last on the relation",
      "A model that defines order or last on its class keeps its own"

    # What the conformance must have seen for the members to stand.
    SEEN = %i[model_identity fresh_relation sorted_symbols sorted_directions counted loaded limited empty zero
      nil_argument collection invalid_direction raw_sql].to_h { [_1, true] }.freeze

    # Arel.sql with no binds gives a SqlLiteral, a String, and gives a
    # SqlLiteral back as it is; with binds it gives a bound literal, untyped.
    ARELS = <<~RBS
      module ::Arel
        def self.sql: (::String, ?retryable: boolish) -> ::Arel::Nodes::SqlLiteral
                    | (::String, *untyped, ?retryable: boolish, **untyped) -> untyped
      end
      module ::Arel::Nodes
      end
      class ::Arel::Nodes::SqlLiteral < ::String
      end
    RBS

    # The plain Strings Rails takes without Arel.sql for one column. Rails
    # takes a few more forms, such as a table prefix, which stay refused.
    def self.texts(column) = [column, "#{column} ASC", "#{column} DESC", "#{column} asc", "#{column} desc"]

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      # The Arel declaration is written once; one written before would
      # need merging.
      raw = page.part?(:finders)
      raise "Arel is already declared" if raw && page.text.match?(/^(?:module|class) ::Arel\b/)
      page.observed(**SEEN) if raw
      rows = sheets.map do |sheet|
        target = sheet.target
        columns = sheet.model.fetch(:columns).map { _1.fetch(:name) } & sheet.write.keys
        order = columns.empty? ? "" : order_members(columns, target, raw:)
        class_order = raw && columns.any? && !sheet.overridden.include?(:order)
        class_last = raw && !sheet.overridden.include?(:last)
        sheet.member(:order, order, on: raw ? %i[collection relation] : %i[relation]) unless order.empty?
        if raw
          last = "  def last: (?nil) -> #{target}?\n" \
                 "          | (::Integer) -> ::Array[#{target}]\n"
          sheet.member(:order, order.sub("def order", "def self.order"), on: %i[model]) if class_order
          sheet.member(:last, last.sub("def last", "def self.last"), on: %i[model]) if class_last
          sheet.member(:last, last, on: %i[collection relation])
        end
        sheet.found(order_columns: columns, after_sheets: raw ? [ARELS] : [])
        { name: sheet.name, order_columns: columns, raw:, class_order:, class_last:, collection: sheet.facts.fetch(:collection) }
      end
      page.note(models: rows)
    end

    # The symbol and hash forms, and with `raw` the literal and the plain
    # Strings, which stand on the lines of the finders part.
    def self.order_members(columns, target, raw: true)
      texts = columns.flat_map { texts(_1) }.map { "\"#{_1}\"" }.join(" | ")
      keys = columns.map { ":#{_1}" }.join(" | ")
      directions = columns.map { "?#{_1}: (:asc | :desc)" }.join(", ")
      "  def order: ((#{keys}), *(#{keys})) -> #{target}::_Query\n" \
        "           | ({ #{directions} }) -> #{target}::_Query\n" +
        (raw ? "           | (::Arel::Nodes::SqlLiteral) -> #{target}::_Query\n           | ((#{texts}), *(#{texts})) -> #{target}::_Query\n" : "")
    end

    # The uses of one model whose class takes order by id: a column, a
    # direction, a literal, and a plain String, and an unknown column, an
    # unknown direction, and a misspelled String, which are refused.
    def self.examples(probe, report)
      row = report.fetch("models").find { _1.fetch("class_order") && _1.fetch("order_columns").include?("id") } or return
      owner = "::#{row.fetch('name')}"
      missing = +"sigfactory_unknown_order_column"
      missing << "_" while row.fetch("order_columns").include?(missing)
      probe.accepts "#{owner}.order(:id).last", as: "#{owner}?"
      probe.accepts "#{owner}.order(id: :desc).last(2)", as: "::Array[#{owner}]"
      probe.refuses "#{owner}.order(:id).last", as: owner
      probe.refuses "#{owner}.order(:#{missing})", because: "Ruby::UnresolvedOverloading"
      probe.refuses "#{owner}.order(id: :down)", because: "Ruby::UnresolvedOverloading"
      probe.accepts "#{owner}.order(Arel.sql(\"id DESC\")).last", as: "#{owner}?"
      probe.accepts "#{owner}.order(\"id DESC\").last", as: "#{owner}?"
      probe.refuses "#{owner}.order(\"#{missing} DESC\")", because: "Ruby::UnresolvedOverloading"
    end

    # The ending of each plain String after the column's name.
    SUFFIXES = { "" => :bare, " ASC" => :asc_upper, " DESC" => :desc_upper, " asc" => :asc_lower, " desc" => :desc_lower }.freeze

    # For each declaration that got the members (the relation, and where
    # the finders stand the class and the collection), Lean decides that the four order overloads have
    # their shape, that their unions name each column once, that every
    # column is written in every form,
    # and that last gives the record or nil, and an Array of records.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        name = model.fetch("name")
        target = "::#{name}"
        columns = model.fetch("order_columns")
        raw = model.fetch("raw")
        declarations = [[target, :singleton, model.fetch("class_order"), model.fetch("class_last")],
          ["#{target}::_Query", :instance, true, raw]]
        declarations << ["#{target}::_Rows", :instance, true, true] if raw && model.fetch("collection")
        declarations.each do |owner, kind, order, last|
          if order && columns.any?
            written = signatures.methods(owner, :order, kind:).flat_map(&:overloads).map(&:method_type)
            decoded = decode_order(written)
            lean.decide "orderShape", raw, lean.word("#{target}::_Query"), lean.list(decoded.fetch(:overloads).map { |takes, rest, gives|
              "{ takes := #{lean.tag(takes)}, rest := #{rest}, gives := #{lean.string(gives)} }"
            }), about: "#{owner}: the order overloads take keys, fields, a literal, and texts, and give the relation"
            lean.decide "counted", raw, columns.size, *decoded.fetch(:counts), about: "#{owner}: the order unions name each column once"
            lean.decide "columnsWritten", raw, lean.list(columns.map { |column| lean.tuple(lean.word(column), forms(lean, decoded, column)) }),
              about: "#{owner}: each column is written in every form of order"
          end
          next unless last
          written = signatures.methods(owner, :last, kind:).flat_map(&:overloads).map(&:method_type)
          lean.decide "lastShape", lean.word(target), lean.list(written.map { |type| lean.tuple(*decode_last(lean, type)) }),
            about: "#{owner}: last gives a record or nil, and last(n) an Array of records"
        end
      end
    end

    class << self
      private

      # The written order overloads, read into what each takes, the members
      # of each union by column, and how many each union holds.
      def decode_order(written)
        keys, rest, fields, texts, rest_texts = [], [], {}, [], []
        overloads = written.map do |type|
          function = type.type
          lone = function.required_positionals.size == 1 && function.optional_positionals.empty? &&
            function.required_keywords.empty? && function.optional_keywords.empty? && !function.rest_keywords && type.type_params.empty? && !type.block
          first = lone ? function.required_positionals.first.type : nil
          tail = function.rest_positionals&.type
          takes = if first.is_a?(RBS::Types::Union) && first.types.all? { _1.is_a?(RBS::Types::Literal) && _1.literal.is_a?(Symbol) }
                    keys, rest = first.types.map { _1.literal.to_s }, union_literals(tail, Symbol)
                    :keys
                  elsif first.is_a?(RBS::Types::Record)
                    fields = first.all_fields.to_h { |field, (field_type, required)| [field.to_s, required ? nil : field_type.to_s] }
                    :fields
                  elsif first.is_a?(RBS::Types::ClassInstance) && first.to_s == "::Arel::Nodes::SqlLiteral"
                    :literal
                  elsif first.is_a?(RBS::Types::Union) && first.types.all? { _1.is_a?(RBS::Types::Literal) && _1.literal.is_a?(String) }
                    texts, rest_texts = first.types.map(&:literal), union_literals(tail, String)
                    :texts
                  else
                    :other
                  end
          [takes, !tail.nil? && tail.to_s == first.to_s, function.return_type.to_s]
        end
        { overloads:, keys:, rest:, fields:, texts:, rest_texts:,
          counts: [keys.size, rest.size, fields.size, texts.size, rest_texts.size] }
      end

      def union_literals(type, kind)
        return [] unless type.is_a?(RBS::Types::Union)
        type.types.select { _1.is_a?(RBS::Types::Literal) && _1.literal.is_a?(kind) }.map { _1.literal.to_s }
      end

      # What the written overloads give one column, in the words of the
      # model: a written String is the column's name and one ending.
      def forms(lean, decoded, column)
        endings = ->(texts) { lean.tags(texts.filter_map { |text| SUFFIXES[text.delete_prefix(column)] if text.start_with?(column) && SUFFIXES.key?(text.delete_prefix(column)) }) }
        direction = decoded.fetch(:fields)[column]
        "{ key := #{decoded.fetch(:keys).include?(column)}, rest := #{decoded.fetch(:rest).include?(column)}, " \
          "direction := #{direction ? "some #{lean.string(direction)}" : 'none'}, " \
          "texts := #{endings.(decoded.fetch(:texts))}, restTexts := #{endings.(decoded.fetch(:rest_texts))} }"
      end

      # One last overload, in the words of the model: what it takes and
      # the class it gives, optional or in an Array.
      def decode_last(lean, type)
        function = type.type
        params = function.required_positionals + function.optional_positionals + [function.rest_positionals].compact +
          function.required_keywords.values + function.optional_keywords.values + [function.rest_keywords].compact
        takes = if params.size == 1 && function.optional_positionals.size == 1 && function.optional_positionals.first.type.to_s == "nil"
                  :optional_nil
                elsif params.size == 1 && function.required_positionals.size == 1 && function.required_positionals.first.type.to_s == "::Integer"
                  :integer
                else
                  :other
                end
        returned = function.return_type
        gives = if returned.is_a?(RBS::Types::Optional) && returned.type.is_a?(RBS::Types::ClassInstance)
                  "(.optional #{lean.string(returned.type.to_s)})"
                elsif returned.is_a?(RBS::Types::ClassInstance) && returned.name.to_s == "::Array" && returned.args.one? && returned.args.first.is_a?(RBS::Types::ClassInstance)
                  "(.array #{lean.string(returned.args.first.to_s)})"
                else
                  ".other"
                end
        [lean.tag(takes), gives]
      end
    end
  end
end

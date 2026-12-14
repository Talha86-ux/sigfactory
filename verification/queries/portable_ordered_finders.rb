# frozen_string_literal: true

# Record the ordered relation contract shared by models and associations.
module PortableOrderedFinders
  # The model query plan looks up its markers.
  OBSERVED_BY = %w[model_query_conformance].freeze
  MARKERS = { "activerecord" => {
    "lib/active_record/querying.rb" => ["delegate(*QUERYING_METHODS, to: :all)"],
    "lib/active_record/relation/query_methods.rb" => ["def order(*args)", ["spawn.order!(*args)", "spawn._order!(preprocess_order_args(args))"]],
    "lib/active_record/relation/finder_methods.rb" => ["def last(limit = nil)",
      "return find_last(limit) if loaded? || has_limit_or_offset?", "limit ? result.reverse : result.first",
      "limit ? records.last(limit) : records.last"],
    "lib/active_record/associations/collection_proxy.rb" => ["def last(limit = nil)", "load_target if find_from_target?"],
    "lib/arel.rb" => ["def self.sql(sql_string, *positional_binds, retryable: false, **named_binds)",
      "if Arel::Nodes::SqlLiteral === sql_string", "elsif positional_binds.empty? && named_binds.empty?",
      "Arel::Nodes::SqlLiteral.new(sql_string, retryable: retryable)"],
    "lib/arel/nodes/sql_literal.rb" => ["class SqlLiteral < String"]
  } }.freeze
  OBSERVATIONS = %w[model_identity fresh_relation sorted_symbols sorted_directions counted loaded limited empty zero
    nil_argument collection invalid_direction raw_sql].freeze

  # raw: Arel.sql's literal, which order takes as written SQL, and a plain
  # string naming a column with an optional direction. Rails takes a few
  # more forms, such as a table prefix, which stay refused, and raises on
  # any other string. Each accepted string is written out, so a misspelled
  # column is still refused.
  def self.order(columns, target, raw: false)
    texts = columns.flat_map { |column| [column, "#{column} ASC", "#{column} DESC", "#{column} asc", "#{column} desc"] }
      .map { "\"#{_1}\"" }.join(" | ")
    keys = columns.map { |column| ":#{column}" }.join(" | ")
    directions = columns.map { |column| "?#{column}: (:asc | :desc)" }.join(", ")
    "  def order: ((#{keys}), *(#{keys})) -> #{target}::_Query\n" \
      "           | ({ #{directions} }) -> #{target}::_Query\n" +
      (raw ? "           | (::Arel::Nodes::SqlLiteral) -> #{target}::_Query\n           | ((#{texts}), *(#{texts})) -> #{target}::_Query\n" : "")
  end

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

  def self.last(target)
    "  def last: (?nil) -> #{target}?\n" \
      "          | (::Integer) -> ::Array[#{target}]\n"
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:ordered_finders]
    row = report.fetch(:models).find { _1.fetch(:class_order) && _1.fetch(:order_columns).include?("id") }
    return { accepted: 0, rejected: 0 } unless row
    model = row.fetch(:name)
    missing = "sigfactory_unknown_order_column"
    missing += "_" while row.fetch(:order_columns).include?(missing)
    ruby = <<~RUBY
      class OrderedFinderProbe
        def item = ::#{model}.order(:id).last
        def batch = ::#{model}.order(id: :desc).last(2)
        def nonnullable = ::#{model}.order(:id).last
        def nonexistent_column = ::#{model}.order(:#{missing})
        def invalid_direction = ::#{model}.order(id: :down)
        def raw = ::#{model}.order(Arel.sql("id DESC")).last
        def bare_string = ::#{model}.order("id DESC").last
        def misspelled_string = ::#{model}.order("#{missing} DESC")
      end
    RUBY
    rbs = <<~RBS
      class OrderedFinderProbe
        def item: () -> ::#{model}?
        def batch: () -> ::Array[::#{model}]
        def nonnullable: () -> ::#{model}
        def nonexistent_column: () -> void
        def invalid_direction: () -> void
        def raw: () -> ::#{model}?
        def bare_string: () -> ::#{model}?
        def misspelled_string: () -> void
      end
    RBS
    diagnostics = Portable.measure({ "app/ordered_finder_probe.rb" => ruby }, signature + rbs).fetch(:diagnostics)
    expected = [[4, "Ruby::MethodBodyTypeMismatch"], [5, "Ruby::UnresolvedOverloading"], [6, "Ruby::UnresolvedOverloading"], [9, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected ordered finder diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 4, rejected: expected.size }
  end
end

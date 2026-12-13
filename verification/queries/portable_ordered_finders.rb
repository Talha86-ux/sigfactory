# frozen_string_literal: true

# Record the ordered relation contract shared by models and associations.
module PortableOrderedFinders
  MARKERS = { "activerecord" => {
    "lib/active_record/querying.rb" => ["delegate(*QUERYING_METHODS, to: :all)"],
    "lib/active_record/relation/query_methods.rb" => ["def order(*args)", ["spawn.order!(*args)", "spawn._order!(preprocess_order_args(args))"]],
    "lib/active_record/relation/finder_methods.rb" => ["def last(limit = nil)",
      "return find_last(limit) if loaded? || has_limit_or_offset?", "limit ? result.reverse : result.first",
      "limit ? records.last(limit) : records.last"],
    "lib/active_record/associations/collection_proxy.rb" => ["def last(limit = nil)", "load_target if find_from_target?"]
  } }.freeze
  OBSERVATIONS = %w[model_identity fresh_relation sorted_symbols sorted_directions counted loaded limited empty zero
    nil_argument collection invalid_direction].freeze

  def self.order(columns, target)
    keys = columns.map { |column| ":#{column}" }.join(" | ")
    directions = columns.map { |column| "?#{column}: (:asc | :desc)" }.join(", ")
    "  def order: ((#{keys}), *(#{keys})) -> #{target}::_Query\n" \
      "           | ({ #{directions} }) -> #{target}::_Query\n"
  end

  def self.last(target)
    "  def last: (?nil) -> #{target}?\n" \
      "          | (::Integer) -> ::Array[#{target}]\n"
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:ordered_finders]
    row = report.fetch(:models).find { _1.fetch(:class_order) && _1.fetch(:order_columns).include?("id") }
    return { accepted: 0, rejected: 0 } unless row
    model = row.fetch(:name)
    missing = "railscan_unknown_order_column"
    missing += "_" while row.fetch(:order_columns).include?(missing)
    ruby = <<~RUBY
      class OrderedFinderProbe
        def item = ::#{model}.order(:id).last
        def batch = ::#{model}.order(id: :desc).last(2)
        def nonnullable = ::#{model}.order(:id).last
        def nonexistent_column = ::#{model}.order(:#{missing})
        def invalid_direction = ::#{model}.order(id: :down)
      end
    RUBY
    rbs = <<~RBS
      class OrderedFinderProbe
        def item: () -> ::#{model}?
        def batch: () -> ::Array[::#{model}]
        def nonnullable: () -> ::#{model}
        def nonexistent_column: () -> void
        def invalid_direction: () -> void
      end
    RBS
    diagnostics = Portable.measure({ "app/ordered_finder_probe.rb" => ruby }, signature + rbs).fetch(:diagnostics)
    expected = [[4, "Ruby::MethodBodyTypeMismatch"], [5, "Ruby::UnresolvedOverloading"], [6, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected ordered finder diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: expected.size }
  end
end

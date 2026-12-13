# frozen_string_literal: true

# Generate a shop-specific interface for each SQL projection. The synthetic
# module names an anonymous extension only in the checker.
require_relative "../dependencies/inventory"
require "json"

module Selections
  STATES = { "full" => [], "status" => %w[status], "total" => %w[total], "both" => %w[status total] }.freeze
  OPS = [%w[select status], %w[select total], %w[reselect status], %w[reselect total], %w[joins customer], %w[newest_first]].freeze
  TYPES = { "status" => '("pending" | "paid" | "shipped")?', "total" => "::Money[::Integer]" }.freeze

  def self.step(state, op)
    raise unless OPS.include?(op)
    columns = STATES.fetch(state)
    case op.first
    when "select" then STATES.key((columns | [op.last]).sort)
    when "reselect" then op.last
    else state
    end
  end

  def self.verify(state, observation)
    expected = STATES.fetch(state)
    raise unless observation.fetch("columns") == expected && observation.fetch("id_missing") == !expected.empty?
    raise unless observation.fetch("readers") == TYPES.keys.to_h { [_1, expected.empty? || expected.include?(_1)] }
  end

  def self.source!(report, source, cache)
    gem = source.fetch("gems").find { _1["name"] == "activerecord" }
    file = File.join(cache, "#{gem.fetch('id')}.gem")
    raise unless Digest::SHA256.file(file).hexdigest == gem.fetch("sha256")
    paths = { "lib/active_record/scoping/named.rb" => [report.fetch("named")],
              "lib/active_record/relation/query_methods.rb" => report.fetch("sites").values }
    Inventory.sources(file) do |path, entry|
      sites = paths.delete(path) or next
      digest = Digest::SHA256.hexdigest(entry.read)
      raise unless sites.all? { _1.fetch("digest") == digest }
    end
    raise unless paths.empty?
  end

  def self.annotate(text, report)
    raise unless Digest::SHA256.hexdigest(text) == report.fetch("digest")
    lines = text.lines
    start = report.fetch("line") - 2
    raise unless lines[start, 3].map(&:strip) == ["scope :placed, -> { where.not(placed_at: nil) } do",
                                                 "def newest_first = order(placed_at: :desc)", "end"]
    lines[start] = lines[start].chomp + " # @implements ::Order::PlacedExtension\n"
    lines.join
  end

  def self.render(rows)
    raise unless rows.map { _1.values_at("state", "op") }.tally == STATES.keys.product(OPS).tally
    rows.each do |row|
      state, op = row.values_at("state", "op")
      verify(state, row.fetch("before"))
      verify(step(state, op), row.fetch("after"))
    end
    base = +<<~RBS
      class ::Order
        def self.scope: (:placed, ^() [self: ::Order::_Start] -> ::ActiveRecord::Relation) { () [self: singleton(::Order::PlacedExtension)] -> void } -> void
      end
      interface ::Order::_Start
        def where: () -> ::Order::_WhereChain
      end
      interface ::Order::_WhereChain
        def not: (placed_at: nil) -> ::ActiveRecord::Relation
      end
      module ::Order::PlacedExtension : ::Order::_Sort
        def newest_first: () -> ::ActiveRecord::Relation
      end
      interface ::Order::_Sort
        def order: (placed_at: :desc) -> ::ActiveRecord::Relation
      end
    RBS
    STATES.each do |name, columns|
      base << "interface ::Order::_Query#{name.capitalize}\n"
      OPS.group_by(&:first).each do |method, ops|
        arms = ops.map do |op|
          arg = op.size == 2 ? ":#{op.last}" : ""
          "(#{arg}) -> (::ActiveRecord::Relation & ::Order::_Query#{step(name, op).capitalize})"
        end
        base << "  def #{method}: #{arms.join("\n    | ")}\n"
      end
      base << "  def first!: () -> ::Order::_Row#{name.capitalize}\nend\n"
      base << "interface ::Order::_Row#{name.capitalize}\n"
      (columns.empty? ? TYPES.keys : columns).each { base << "  def #{_1}: () -> #{TYPES.fetch(_1)}\n" }
      base << "end\n"
    end
    base
  end
end

if $PROGRAM_NAME == __FILE__
  root, cache = ARGV
  trace = JSON.parse(File.read("#{root}/selection_trace.json"))
  Selections.source!(trace, JSON.parse(File.read("#{root}/source.json")), cache)
  Selections.annotate(File.binread(File.expand_path("../../test/fixture/shop/app/models/order.rb", __dir__)), trace)
  models = File.read("#{root}/key_models.rbs")
  marker = "interface ::Order::_Placed\n"
  raise unless models.scan(marker).one?
  File.write("#{root}/selected_models.rbs", models.sub(marker, marker + "  include ::Order::_QueryFull\n"))
  File.write("#{root}/selections.rbs", Selections.render(trace.fetch("rows")))
end

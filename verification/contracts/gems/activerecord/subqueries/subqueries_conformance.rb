# frozen_string_literal: true

# Runs where with a relation as a value on the bundle's own Active
# Record, on tables of its own in memory. It sees that a relation that
# selects a column, and one that selects nothing, as the value of a
# column key, of where.not, and of a belongs_to key, find the rows of
# the subquery; that a relation that selects nothing stands for its
# model's primary key; and that a relation of a model with no primary key
# and no select does not run. It hands the contract what held. It runs in
# the bundle that the conformances share, whose application gives Active
# Record.

require_relative "../../../conformance"

Contracts::Conformance.run("subqueries", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_subquery_shelves) { |t| t.string :label }
  check.table(:sigfactory_subquery_rows) do |t|
    t.bigint :sigfactory_subquery_shelf_id
    t.bigint :copy_of
  end
  check.table(:sigfactory_subquery_tallies, id: false) { |t| t.bigint :shelf }
  # The association finds its class by name, so the classes are constants.
  space = Module.new
  Object.const_set(:SigfactorySubqueries, space)
  shelf = space.const_set(:Shelf, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_subquery_shelves" })
  row = space.const_set(:Row, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_subquery_rows"
    belongs_to :sigfactory_subquery_shelf, class_name: "SigfactorySubqueries::Shelf", optional: true
  end)
  tally = space.const_set(:Tally, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_subquery_tallies" })

  check.observing do
    top, low, bare = %w[top low bare].map { shelf.create!(label: _1) }
    kept = [top, low].map { row.create!(sigfactory_subquery_shelf: _1, copy_of: _1.id) }
    tally.create!(shelf: top.id)
    labelled = shelf.where(label: %w[top low])
    ids = ->(relation) { relation.order(:id).pluck(:id) }
    held = []
    check.holds("a relation that selects a column, or nothing, is a subquery on a column key and on where.not") do
      ids.(row.where(sigfactory_subquery_shelf_id: labelled.select(:id))) == kept.map(&:id) &&
        ids.(row.where(sigfactory_subquery_shelf_id: labelled)) == kept.map(&:id) &&
        ids.(row.where(copy_of: labelled.where(label: "top"))) == [kept.first.id] &&
        ids.(row.where.not(sigfactory_subquery_shelf_id: shelf.where(id: bare.id))) == kept.map(&:id) &&
        ids.(row.where(sigfactory_subquery_shelf_id: shelf.where(id: top.id).select(:label).reselect(:id))) == [kept.first.id]
    end
    held << "column"
    check.holds("a relation is a subquery on a belongs_to key, with a select and with none") do
      ids.(row.where(sigfactory_subquery_shelf: labelled)) == kept.map(&:id) &&
        ids.(row.where(sigfactory_subquery_shelf: labelled.select(:id))) == kept.map(&:id)
    end
    held << "association"
    check.holds("a relation that selects nothing stands for its model's primary key") do
      row.where(sigfactory_subquery_shelf_id: labelled).to_sql.include?(%(SELECT "sigfactory_subquery_shelves"."id" FROM))
    end
    check.holds("a relation of a model with no primary key runs with a select, and not without one") do
      with_select = ids.(row.where(copy_of: tally.select(:shelf))) == [kept.first.id]
      without = begin
        row.where(copy_of: tally.all).to_a
        false
      rescue ActiveRecord::StatementInvalid, ArgumentError
        true
      end
      with_select && without
    end
    held << "primary_key"
    check.saw(held:)
  end
end

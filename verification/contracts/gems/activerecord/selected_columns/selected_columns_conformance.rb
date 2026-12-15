# frozen_string_literal: true

# Selects on the bundle's own Active Record, on tables of its own in
# memory. It sees that select and reselect with columns, through the
# class, a where, and a collection, give a relation of the model whose
# records are the model's, and that keeps the extensions of a scope and
# of an association; that select with a block, on the class, a
# relation, and a collection with a record built and not saved, gives an
# Array of the model's records; and that select with a block and a
# field, or with neither, raises. It also sees the hole the contract
# leaves: a reader of a column that was not selected raises
# ActiveModel::MissingAttributeError. It hands the contract the forms
# that held. It runs in the bundle that the conformances share, whose
# application gives Active Record.

require_relative "../../../conformance"

Contracts::Conformance.run("selected_columns", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_selected_shelves) { |t| t.string :label }
  check.table(:sigfactory_selected_rows) do |t|
    t.bigint :sigfactory_selected_shelf_id
    t.string :label
    t.integer :count
  end
  # The association finds its class by name, so the classes are constants.
  space = Module.new
  Object.const_set(:SigfactorySelectedColumns, space)
  row = space.const_set(:Row, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_selected_rows"
    belongs_to :sigfactory_selected_shelf, class_name: "SigfactorySelectedColumns::Shelf", optional: true
    scope :shown, -> { where.not(id: nil) } do
      def newest_first = order(id: :desc)
    end
  end)
  shelf = space.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_selected_shelves"
    has_many :sigfactory_selected_rows, class_name: "SigfactorySelectedColumns::Row", foreign_key: :sigfactory_selected_shelf_id do
      def labelled = where.not(label: nil)
    end
  end)

  check.observing do
    holder = shelf.create!(label: "top")
    2.times { |i| row.create!(label: "row #{i}", count: i, sigfactory_selected_shelf: holder) }
    collection = -> { holder.sigfactory_selected_rows }
    of_the_model = lambda do |relation|
      relation.is_a?(ActiveRecord::Relation) && relation.model == row && relation.to_a.size == 2 && relation.to_a.all?(row)
    end
    forms = {
      "class" => -> { of_the_model.(row.select(:label, :count)) && of_the_model.(row.reselect(:label)) },
      "relation" => lambda do
        where = row.where(sigfactory_selected_shelf_id: holder.id)
        of_the_model.(where.select(:label)) && of_the_model.(where.select(:id).reselect(:count, :label))
      end,
      "collection" => -> { of_the_model.(collection.().select(:label, :count)) },
      "block" => lambda do
        collection.().load
        collection.().build(label: "built")
        picked = [row.select { true }, row.where.not(id: nil).select { true }, collection.().select { true }]
        picked.map(&:class).uniq == [Array] && picked.map(&:size) == [2, 2, 3] && picked.flatten.all?(row)
      end
    }
    forms.each do |form, holds|
      check.holds("select with #{form == 'block' ? 'a block' : "columns through the #{form}"} gives what the members say") { holds.() }
    end
    check.holds("select and reselect with columns keep the extensions of a scope and of an association") do
      [row.shown.select(:label), row.shown.reselect(:label), collection.().select(:label), collection.().where(count: 0).reselect(:label)]
        .zip(%i[newest_first newest_first labelled labelled]).all? { |relation, method| relation.respond_to?(method) }
    end
    check.holds("select with a block and a field, or with neither, raises") do
      [-> { row.select(:label) { true } }, -> { row.select }].all? do |call|
        call.()
        false
      rescue ArgumentError
        true
      end
    end
    check.holds("a reader of a column that was not selected raises, which the type does not refuse") do
      row.select(:label).first.count
      false
    rescue ActiveModel::MissingAttributeError
      true
    end
    check.saw(forms: forms.keys)
  end
end

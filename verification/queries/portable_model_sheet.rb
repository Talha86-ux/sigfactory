# frozen_string_literal: true

require "prism"

# One model's sheet in the model query stage: what the stage collected
# for the model before it writes a line.
#
# It holds four tables by key (a column, an enum, an alias, a nested
# attribute, a writer): the type `create!` and `new` take for the key
# (`write`), the type `where` takes (`where`), the type `pluck` gives,
# which is also what a record reads for the key (`pluck`), and where a
# pluck that reads the table's rows gives less, that type (`stored`): a
# collection's pluck maps its records, built ones too, and keeps `pluck`.
# And it holds the members of each declaration the model gets,
# by the family that adds them: the model's class, its relation
# (`_Query`), its collection (`_Rows`), its where chain, and its relation
# after a left join.
#
# The families of the stage (portable_model_queries.rb) fill a sheet, each
# with its own keys and members, and say what they found as `facts`, which
# become the model's row of the report. The writer there prints a sheet.
# So the order of the members in the signatures is here, in one list a
# declaration, and no family knows where another family's members go.
#
# A family that is a contract of a folder fills the sheet with the same
# words (`page.models` gives the sheets). The sheet counts what was put
# on it, so the pipeline knows which contract wrote for a model.
#
# A sheet reads the model's class body and nothing else: no library code,
# no conformance, no signature text.
class PortableModelSheet
  # The families in the order their members stand in each declaration.
  ORDER = {
    model: %i[types macros aliases virtual_attributes nested_attributes validations enums aggregates pluck select none where joins create
      construction writers index predicates dirty order last batches],

    collection: %i[none where create pluck select aggregates each batches joins query_methods order last subquery],
    chain: %i[where],
    relation: %i[none where finders pluck select aggregates each batches distinct joins includes order last class_methods subquery],
    left: %i[where distinct pluck subquery]
  }.freeze

  attr_reader :name, :model, :klass, :target, :write, :where, :pluck, :stored, :facts

  # How many keys and members were put on the sheet so far.
  attr_reader :entries

  def initialize(name, model, klass)
    @name = name
    @model = model
    @klass = klass
    @target = "::#{name}"
    @write = {}
    @where = {}
    @pluck = {}
    @stored = {}
    @facts = {}
    @entries = 0
    @members = ORDER.to_h { |declaration, families| [declaration, families.to_h { [_1, +""] }] }
  end

  def statements = klass.body&.body || []
  def calls = statements.grep(Prism::CallNode)
  def defs = statements.grep(Prism::DefNode)

  # The class methods the model's own body defines: the stage leaves the
  # class's method of that name as the model wrote it.
  def overridden = defs.select(&:receiver).map(&:name)
  def instance_defs = defs.reject(&:receiver).map { _1.name.to_s }

  # Puts one key in the tables: the type `create!` and `new` take for it,
  # the type `where` takes, the type `pluck` gives, and the type a pluck
  # of the table's rows gives. A table that the call does not name does
  # not get the key.
  def key(name, write: nil, where: nil, pluck: nil, stored: nil)
    @write[name] = write if write
    @where[name] = where if where
    @pluck[name] = pluck if pluck
    @stored[name] = stored if stored
    @entries += 1
  end

  # Adds the text of one family to the declarations named. A family may
  # add to a declaration more than once; the texts stay in that order.
  def member(family, text, on:)
    on.each do |declaration|
      slot = @members.fetch(declaration).fetch(family) { raise ArgumentError, "#{family} has no place in the #{declaration} of a model" }
      slot << text
    end
    @entries += 1 unless text.empty?
  end

  # What a family found for the model, by the name the families after it
  # and the model's row of the report read it by.
  def found(**facts) = @facts.merge!(facts)

  # The members of one declaration, in its order.
  def members(declaration) = @members.fetch(declaration).values.join

  # Whether the model's class has a member that starts so, among the
  # families up to the one that asks and what that one added so far: a
  # family that adds a method per column leaves a name that is typed.
  def declares?(start, upto:)
    families = ORDER.fetch(:model)
    families.first(families.index(upto) + 1).any? { @members.fetch(:model).fetch(_1).include?(start) }
  end
end

# frozen_string_literal: true

require "prism"

# One model's sheet in the model query stage: what the stage collected
# for the model before it writes a line.
#
# It holds three tables by key (a column, an enum, an alias, a nested
# attribute, a writer): the type `create!` and `new` take for the key
# (`write`), the type `where` takes (`where`), and the type `pluck` gives
# (`pluck`). And it holds the members of each declaration the model gets,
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
# A sheet reads the model's class body and nothing else: no library code,
# no conformance, no signature text.
class PortableModelSheet
  # The families in the order their members stand in each declaration.
  ORDER = {
    model: %i[types macros aliases nested_attributes validations enums aggregates pluck where joins create
      construction writers index predicates dirty order last factories string_builders],
    collection: %i[where create pluck aggregates each joins query_methods order last],
    chain: %i[where],
    relation: %i[where finders pluck aggregates each distinct joins includes order last class_methods],
    left: %i[where distinct pluck]
  }.freeze

  attr_reader :name, :model, :klass, :target, :write, :where, :pluck, :facts

  def initialize(name, model, klass)
    @name = name
    @model = model
    @klass = klass
    @target = "::#{name}"
    @write = {}
    @where = {}
    @pluck = {}
    @facts = {}
    @members = ORDER.to_h { |declaration, families| [declaration, families.to_h { [_1, +""] }] }
  end

  def statements = klass.body&.body || []
  def calls = statements.grep(Prism::CallNode)
  def defs = statements.grep(Prism::DefNode)

  # The class methods the model's own body defines: the stage leaves the
  # class's method of that name as the model wrote it.
  def overridden = defs.select(&:receiver).map(&:name)
  def instance_defs = defs.reject(&:receiver).map { _1.name.to_s }

  # Adds the text of one family to the declarations named. A family may
  # add to a declaration more than once; the texts stay in that order.
  def member(family, text, on:)
    on.each do |declaration|
      slot = @members.fetch(declaration).fetch(family) { raise ArgumentError, "#{family} has no place in the #{declaration} of a model" }
      slot << text
    end
  end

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

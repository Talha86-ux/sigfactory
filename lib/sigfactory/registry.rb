# frozen_string_literal: true
# rbs_inline: enabled

module Sigfactory
  # The query methods sigfactory writes for every model, each with the kind of
  # argument it takes. Signatures writes one code path per kind, and Diagnosis
  # reads the same kinds to say what a failed call got wrong.
  module Registry
    # kind: what the arguments name. returns: what a call returns, by name.
    # unsaved is a record whose row may not be written yet: no database
    # has held it to its NOT NULL columns, so a reader of one can be nil.
    # many: a columns method takes any number of columns. directions: order
    # takes column: :asc | :desc keywords. block: the method takes a block
    # that receives a record. also: overloads written as they are, with
    # %{model}, %{relation}, %{key}, %{returns}, and %{names}, the literal
    # symbols of the names a column or attribute kind takes. %{column_touch}
    # adds the touch keyword when Rails accepts it. Lead overloads
    # come first, because Steep takes the first overload that fits. common:
    # other Ruby objects answer the name too, such as an Array's sum or a
    # form object's assign_attributes, so a call on a receiver of unknown
    # type may not be a query.
    Entry = Data.define(
      :name, #: String
      :kind, #: Symbol
      :receivers, #: Array[Symbol]
      :returns, #: Symbol
      :many, #: bool
      :directions, #: bool
      :block, #: bool
      :lead, #: Array[String]
      :also, #: Array[String]
      :common #: bool
    )

    QUERY = %i[class relation proxy].freeze #: Array[Symbol]
    SQL = "(::String sql, *untyped binds) -> %{returns}" #: String

    # @rbs name: String
    # @rbs kind: Symbol
    # @rbs returns: Symbol
    # @rbs receivers: Array[Symbol]
    # @rbs many: bool
    # @rbs directions: bool
    # @rbs block: bool
    # @rbs lead: Array[String]
    # @rbs also: Array[String]
    # @rbs common: bool
    #: (String, Symbol, Symbol, ?receivers: Array[Symbol], ?many: bool, ?directions: bool, ?block: bool, ?lead: Array[String], ?also: Array[String], ?common: bool) -> Entry
    def self.entry(name, kind, returns, receivers: QUERY, many: false, directions: false, block: false, lead: [], also: [], common: false)
      Entry.new(name: name, kind: kind, receivers: receivers, returns: returns, many: many, directions: directions, block: block, lead: lead, also: also,
                common: common)
    end

    # Both the model's relation and the verifier's query interface need
    # the same two results. An empty query gives nil or an empty array.
    # @rbs model: String
    #: (String) -> Array[String]
    def self.finder_types(model) = ["() -> #{model}?", "(::Integer) -> ::Array[#{model}]"]

    # Research (SIGFACTORY_RELATION_READS=1, a condition): the methods that
    # read the records of a relation. count gives a Hash on a grouped
    # relation. The registry already writes group as untyped and minimum and
    # maximum as one value, so a relation it types is taken as one that no
    # scope groups; these take the same premise. any?, many?, none?, and
    # one? load the records or ask the database, and give true or false
    # either way.
    RELATION_READS = [
      entry("to_a", :no_arguments, :records, receivers: %i[relation proxy], common: true),
      entry("records", :no_arguments, :records, receivers: %i[relation proxy], common: true),
      entry("count", :no_arguments, :integer, also: ["(::Symbol | ::String column_name) -> %{returns}", "() { (%{model}) -> boolish } -> %{returns}"], common: true),
      entry("size", :no_arguments, :integer, receivers: %i[relation proxy], common: true),
      entry("length", :no_arguments, :integer, receivers: %i[relation proxy], common: true),
      entry("empty?", :no_arguments, :bool, receivers: %i[relation proxy], common: true),
      *%w[any? many? none? one?].map { entry(_1, :no_arguments, :bool, also: ["() { (%{model}) -> boolish } -> %{returns}"], common: true) },
      entry("sole", :no_arguments, :record, common: true)
    ].freeze #: Array[Entry]

    METHODS = [
      entry("first", :finder, :record_or_nil, common: true),
      entry("last", :finder, :record_or_nil, common: true),
      entry("take", :finder, :record_or_nil, common: true),
      # find_signed reads a signed id and finds the record with find_by, so
      # it gives nil when the signature, the purpose, or the row does not
      # hold. The id is a String from the outside, so it stays untyped.
      entry("find_signed", :signed_id, :record_or_nil),
      entry("first!", :required_finder, :record, common: true),
      entry("last!", :required_finder, :record, common: true),
      entry("take!", :required_finder, :record, common: true),
      # An empty receiver can return a copy of the other relation.
      entry("or", :relation, :relation, common: true),

      # none empties a new scope and keeps the model for later calls.
      entry("none", :no_arguments, :relation, common: true),

      # A condition names a column, a belongs_to association by its record, or
      # an association or table for nested conditions.
      # where() starts a chain, an Object that answers not, missing, and
      # associated, as the model's interface _WhereChain declares them.
      entry("where", :conditions, :relation, lead: ["() -> (::Object & %{model}::_WhereChain)"], also: [SQL, "(::Hash[::String, untyped] conditions) -> %{returns}"]),
      entry("not", :conditions, :relation, receivers: %i[where_chain], also: [SQL, "(::Hash[::String, untyped] conditions) -> %{returns}"], common: true),
      entry("missing", :association_names, :relation, receivers: %i[where_chain], common: true),
      entry("associated", :association_names, :relation, receivers: %i[where_chain], common: true),
      entry("rewhere", :conditions, :relation),
      entry("find_by", :conditions, :record_or_nil, also: [SQL]),
      entry("find_by!", :conditions, :record, also: [SQL]),
      entry("exists?", :conditions, :bool, also: ["() -> bool", "(%{key} | ::Array[untyped] | false conditions) -> bool"]),
      entry("destroy_by", :conditions, :untyped, also: [SQL, "(::Hash[::String, untyped] conditions) -> %{returns}"]),
      entry("delete_by", :conditions, :untyped, also: [SQL, "(::Hash[::String, untyped] conditions) -> %{returns}"]),
      # find_or_create_by gives what create gives where no row matches.
      entry("find_or_create_by", :conditions, :unsaved, block: true),
      entry("find_or_create_by!", :conditions, :unsaved, block: true),
      entry("find_or_initialize_by", :conditions, :unsaved, block: true),
      # first_or_initialize and first_or_create give the first record the
      # query finds, or what new or create gives with the attributes when it
      # finds none, which may be unsaved: create returns its record whether
      # save wrote it or not. first_or_create! gives what create! gives.
      entry("first_or_initialize", :attributes, :unsaved, block: true),
      entry("first_or_create", :attributes, :unsaved, block: true),
      entry("first_or_create!", :attributes, :unsaved, block: true),
      entry("create_with", :conditions, :relation, also: ["(nil) -> %{returns}"]),

      # Attributes name what an assignment accepts. A Hash with String keys,
      # such as permitted params, is taken as it is. create returns the
      # record whether save wrote its row or not, so it may be unsaved, as
      # new's is. So may create!'s: a callback that raises
      # ActiveRecord::Rollback ends save! without an error, and the record
      # stays unsaved.
      entry("new", :attributes, :unsaved, block: true, common: true),
      entry("build", :attributes, :unsaved, receivers: %i[relation proxy], block: true, common: true),
      entry("create", :attributes, :unsaved, block: true, common: true),
      entry("create!", :attributes, :unsaved, block: true, common: true),
      # update, update!, and toggle! save in a transaction that gives nil
      # when a callback raises ActiveRecord::Rollback, which the transaction
      # absorbs (the record_persistence contract).
      entry("update", :attributes, :bool_or_nil, receivers: %i[record], common: true),
      entry("update!", :attributes, :true_or_nil, receivers: %i[record], common: true),
      entry("assign_attributes", :attributes, :void, receivers: %i[record], common: true),

      # A write past the writers names columns, as keywords or as a literal
      # symbol, and goes to the database, which has no column for an
      # attribute with none. A change in memory takes any attribute. Each
      # also takes a name as a String, which is not checked. Whether an
      # attribute's value can be counted up depends on what its class
      # answers, so a counter takes any of them.
      entry("update_columns", :column_values, :bool, receivers: %i[record]),
      entry("update_column", :column, :bool, receivers: %i[record], also: ["(%{names} | ::String name, untyped value%{column_touch}) -> bool"]),
      entry("increment!", :column, :record, receivers: %i[record], also: ["(%{names} | ::String attribute, ?untyped by, ?touch: untyped) -> %{model}"]),
      entry("decrement!", :column, :record, receivers: %i[record], also: ["(%{names} | ::String attribute, ?untyped by, ?touch: untyped) -> %{model}"]),
      entry("increment", :attribute, :record, receivers: %i[record], also: ["(%{names} | ::String attribute, ?untyped by) -> %{model}"], common: true),
      entry("decrement", :attribute, :record, receivers: %i[record], also: ["(%{names} | ::String attribute, ?untyped by) -> %{model}"], common: true),
      entry("toggle", :attribute, :record, receivers: %i[record], also: ["(%{names} | ::String attribute) -> %{model}"], common: true),
      entry("toggle!", :attribute, :bool_or_nil, receivers: %i[record], also: ["(%{names} | ::String attribute) -> %{returns}"]),

      # Columns are literal symbols of the column names.
      entry("order", :columns, :relation, many: true, directions: true),
      entry("reorder", :columns, :relation, many: true, directions: true),
      entry("select", :columns, :relation, many: true, also: ["() { (%{model}) -> boolish } -> ::Array[%{model}]"], common: true),
      entry("group", :columns, :untyped, many: true, common: true),
      entry("pluck", :columns, :each_read, many: true),
      entry("pick", :columns, :one_read, many: true),
      entry("minimum", :columns, :one_read, common: true),
      entry("maximum", :columns, :one_read, common: true),
      entry("sum", :columns, :untyped, also: ["[T] (?T initial_value) { (%{model}) -> T } -> T"], common: true),
      entry("average", :columns, :untyped, common: true),

      # A calculation names its operation, then a column, or nil for a count.
      entry("calculate", :calculation, :untyped),

      # Associations are literal symbols of the association names; a nested
      # hash is not checked.
      entry("includes", :associations, :relation),
      entry("preload", :associations, :relation),
      entry("eager_load", :associations, :relation),
      entry("joins", :associations, :relation, also: ["(::String sql) -> %{returns}"]),
      entry("left_joins", :associations, :relation, also: ["(::String sql) -> %{returns}"]),
      entry("left_outer_joins", :associations, :relation, also: ["(::String sql) -> %{returns}"]),

      # find takes what the primary key accepts.
      entry("find", :key, :record, also: ["() { (%{model}) -> boolish } -> %{model}?"], common: true),

      *RELATION_READS.select { ENV["SIGFACTORY_RELATION_READS"] == "1" }
    ].freeze #: Array[Entry]

    BY_NAME = METHODS.group_by(&:name).freeze #: Hash[String, Array[Entry]]

    # The names only Active Record answers, so a call to one is a query
    # whatever its receiver turns out to be.
    QUERIES = METHODS.reject(&:common).map(&:name).uniq.freeze #: Array[String]

    # The entry for a call on a receiver, or nil when sigfactory does not write
    # that method there.
    # @rbs name: String
    # @rbs receiver: Symbol
    #: (String, Symbol) -> Entry?
    def self.find(name, receiver) = BY_NAME.fetch(name, []).find { _1.receivers.include?(receiver) }
  end
end

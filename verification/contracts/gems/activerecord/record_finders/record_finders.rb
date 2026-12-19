# frozen_string_literal: true

# The contract of the finders that take a count: first, last, and take on
# a model, its relation, its association relation, and its collection
# give one record of the model
# or nil, and with a count an Array of the model's records. README.md
# beside this file says what it stands on. The forms ending in ! raise
# when there is no record.
#
# It gives the types to the gem alone, for the relation class and the
# collection class Active Record makes for each model and for the model's
# own object. The pipeline types first on its own sheets through the
# query conditions, so this contract writes nothing there.
#
# Boundary: this file names the methods and their bodies, and nothing of
# the application. It loads no gem; record_finders_conformance.rb runs
# the finders on the bundle's own Active Record.

require_relative "../../../contract"

module Contracts
  class RecordFinders < Contract
    about "first, last, and take on a model, its relation, its association relation, and its collection: one record of the model or nil, and with a count an Array of the model's records. Their forms ending in ! return one record or raise."
    after "relation_batches"

    stands_on "activerecord",
      "lib/active_record/relation/finder_methods.rb" => [
        "first || raise_record_not_found_exception!", "last || raise_record_not_found_exception!", "take || raise_record_not_found_exception!",
        "def first(limit = nil)", "find_nth 0", "find_nth_with_limit(0, limit)",
        "@offsets[index] ||= find_nth_with_limit(index, 1).first",
        "records[index, limit] || []", "relation.limit(limit).to_a",
        "def last(limit = nil)", "return find_last(limit) if loaded? || has_limit_or_offset?", "limit ? result.reverse : result.first",
        "limit ? records.last(limit) : records.last",
        "ActiveRecord::FinderMethods#take: limit ? find_take_with_limit(limit) : find_take",
        "ActiveRecord::FinderMethods#find_take: records.first",
        "ActiveRecord::FinderMethods#find_take: @take ||= limit(1).records.first",
        "ActiveRecord::FinderMethods#find_take_with_limit: records.take(limit)",
        "ActiveRecord::FinderMethods#find_take_with_limit: limit(limit).to_a"
      ],
      "lib/active_record/relation.rb" => ["def records # :nodoc:", "@records"],
      "lib/active_record/associations/collection_proxy.rb" => [
        "def last(limit = nil)", "load_target if find_from_target?",
        "ActiveRecord::Associations::CollectionProxy#take: super",
        "ActiveRecord::Associations::CollectionProxy#find_nth_with_limit: super"
      ],
      "lib/active_record/scoping/named.rb" => ["ActiveRecord::Scoping::Named::ClassMethods#all: default_scoped(all_queries: all_queries)"],
      "lib/active_record/association_relation.rb" => ["ActiveRecord::AssociationRelation#exec_queries: super do |record|"]
    # The delegate line of a model's own object is held by its digest in
    # the gem's file, not by a marker: a marker in a class body holds no
    # body.
    stands_on "activerecord", "lib/active_record/querying.rb" => []
    # The method that a `delegate` line becomes is written by these two.
    stands_on "activesupport",
      "lib/active_support/core_ext/module/delegation.rb" => ["def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"],
      "lib/active_support/delegation.rb" => ["ActiveSupport::Delegation::<<self#generate: owner.module_eval(method_def.join(\";\"), file, line)"]
    at_run_time "loaded?",
      free: "a loaded relation slices its records and one that queries reads a limited query, and both give records of the model, or an Array of them for a count"
    at_run_time "@offsets",
      free: "find_nth keeps the first record of a limit of one, or nil, which first gives back as it is"
    at_run_time "@take",
      free: "find_take keeps the first record of a limit of one, or nil, which take gives back as it is"
    at_run_time "the rows a query loads", free: "a finder gives whatever rows the relation loads, and the types name only the model's class, " \
      "which each loaded record is an instance of"
    # It runs them on a relation, a loaded relation, a collection, a loaded
    # collection, and a model's class, on tables of its own, with a count
    # and without one, on rows and on none.
    observed_by "record_finders_conformance"
    assumes "a model's relation class, its collection class, and its own object answer first, last, take and their forms ending in ! with Active Record's own defs; " \
            "the gem withholds the type where the app holds another"

    TYPE = "() -> ::%{model}? | (::Integer) -> ::Array[::%{model}]"
    # The parameters of a delegate line's def, as the skeleton writes
    # them: generate writes (...) when it cannot read the target's method.
    SHAPE = "(*untyped, **untyped)"
    DELEGATE = ["Module#delegate", "ActiveSupport::Delegation::<<self#generate"].freeze

    FIRST = ["ActiveRecord::FinderMethods#first", "ActiveRecord::FinderMethods#find_nth", "ActiveRecord::FinderMethods#find_nth_with_limit"].freeze
    LAST = ["ActiveRecord::FinderMethods#last", "ActiveRecord::FinderMethods#find_last", *FIRST].freeze
    TAKE = ["ActiveRecord::FinderMethods#take", "ActiveRecord::FinderMethods#find_take", "ActiveRecord::FinderMethods#find_take_with_limit",
      "ActiveRecord::Relation#records"].freeze
    BY = { "first" => FIRST, "last" => LAST, "take" => TAKE }.freeze
    # A collection loads its target first where it reads from it, and its
    # slice of records goes through its own find_nth_with_limit.
    PROXY_NTH = "ActiveRecord::Associations::CollectionProxy#find_nth_with_limit"
    PROXY = {
      "first" => ["ActiveRecord::FinderMethods", [*FIRST, PROXY_NTH]],
      "last" => ["ActiveRecord::Associations::CollectionProxy", ["ActiveRecord::Associations::CollectionProxy#last", *LAST, PROXY_NTH]],
      "take" => ["ActiveRecord::Associations::CollectionProxy", ["ActiveRecord::Associations::CollectionProxy#take", *TAKE]]
    }.freeze

    # A query through an association is an association relation, which
    # answers the finders with FinderMethods too and loads its records
    # with an exec_queries of its own that gives what the relation's gives,
    # after it sets each record's inverse and strict loading.
    ASSOCIATED = "ActiveRecord::AssociationRelation#exec_queries"

    BY.each do |method, by|
      gives "%{model}::ActiveRecord_Relation##{method}", TYPE, by:, expands: "models", answered_by: "ActiveRecord::FinderMethods"
      gives "%{model}::ActiveRecord_AssociationRelation##{method}", TYPE, by: [*by, ASSOCIATED], expands: "models", answered_by: "ActiveRecord::FinderMethods"
      answered_by, proxy = PROXY.fetch(method)
      gives "%{model}::ActiveRecord_Associations_CollectionProxy##{method}", TYPE, by: proxy, expands: "models", answered_by: answered_by
      # The model's own object hands the call to `all`, a relation of the
      # model, with the delegate line of Querying.
      gives "%{model}::<<self##{method}", TYPE, defined_by: "delegate(*QUERYING_METHODS, to: :all)", shape: SHAPE,
        by: [*DELEGATE, "ActiveRecord::Scoping::Named::ClassMethods#all", *by], expands: "models", answered_by: "ActiveRecord::Querying"
    end

    # The collection inherits the raising method. The call inside it
    # still goes through the collection's own last or take.
    BY.each do |method, by|
      finder = "ActiveRecord::FinderMethods##{method}!"
      gives "%{model}::ActiveRecord_Relation##{method}!", "() -> ::%{model}", by: [finder, *by],
        expands: "models", answered_by: "ActiveRecord::FinderMethods"
      gives "%{model}::ActiveRecord_AssociationRelation##{method}!", "() -> ::%{model}", by: [finder, *by, ASSOCIATED],
        expands: "models", answered_by: "ActiveRecord::FinderMethods"
      gives "%{model}::ActiveRecord_Associations_CollectionProxy##{method}!", "() -> ::%{model}", by: [finder, *PROXY.fetch(method).last],
        expands: "models", answered_by: "ActiveRecord::FinderMethods"
      gives "%{model}::<<self##{method}!", "() -> ::%{model}", defined_by: "delegate(*QUERYING_METHODS, to: :all)", shape: SHAPE,
        by: [*DELEGATE, "ActiveRecord::Scoping::Named::ClassMethods#all", finder, *by], expands: "models", answered_by: "ActiveRecord::Querying"
    end

    def self.write(page)
      page.observed
      nil
    end

    # RecordFinders.lean holds the types the gem ships, for each finder
    # on each receiver, to the shapes the model gives: one record or nil
    # without a count, an Array with one, and one record from the form
    # ending in !. The contract writes no signature of its own, so the
    # types are read from `gives`.
    def self.certify(lean, _report, _signatures)
      shipped = gives.to_h { [_1.fetch(:method), _1.fetch(:type)] }
      shape = lambda do |text|
        case text.strip
        when "::%{model}?" then ".optional"
        when "::Array[::%{model}]" then ".array"
        when "::%{model}" then ".single"
        else ".other"
        end
      end
      returns = ->(type) { type.split(" | ").map { _1[/-> (.+)\z/, 1].to_s } }
      rows = %w[ActiveRecord_Relation ActiveRecord_Associations_CollectionProxy <<self].product(BY.keys).map do |receiver, method|
        owner = receiver == "<<self" ? "%{model}::<<self" : "%{model}::#{receiver}"
        plain = returns.(shipped.fetch("#{owner}##{method}"))
        lean.tuple(shape.(plain[0].to_s), shape.(plain[1].to_s), shape.(returns.(shipped.fetch("#{owner}##{method}!")).first.to_s))
      end
      lean.decide "agrees", lean.list(rows), about: "Each finder's shipped type is one record or nil, an Array with a count, and one record with !."
    end

    def self.examples(_probe, _report) = nil
  end
end

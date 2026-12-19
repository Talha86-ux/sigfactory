# frozen_string_literal: true

# The contract of the methods that write a record's attributes: update,
# update!, assign_attributes, update_columns, update_column, increment,
# decrement, toggle, and their ! forms, on a record of each model. Each
# takes what the registry's entry of its name takes, built from the
# model's writers or columns, and gives what the body gives: update the
# save's status, update! true or a raise, assign_attributes nothing,
# update_columns and update_column whether one row was written, the
# counters and toggle the record itself, toggle! the save's status, and
# destroy! the record or true. A
# save runs in with_transaction_returning_status, which gives nil where a
# callback raises ActiveRecord::Rollback, so save, update, and toggle!
# give a bool or nil, and save! and update! true or nil. It
# types save and save! as well, which update, update!, and toggle! give
# the result of: where the app or a gem holds another save, save is
# untyped, and the methods that give its result fall with it.
# README.md beside this file says what it stands on.
#
# It gives the types to the gem alone, for a record of each model. The
# pipeline types update and update! on its own sheets through the
# updates contract, so this contract writes nothing there.
#
# Boundary: this file names the methods and their bodies, and nothing of
# the application. It loads no gem; record_persistence_conformance.rb
# runs the methods on the bundle's own Active Record.

require_relative "../../../contract"

module Contracts
  class RecordPersistence < Contract
    about "save, update, update!, assign_attributes, update_columns, update_column, increment, decrement, toggle, their ! forms, and destroy! on a record: " \
          "the arguments the registry builds from the model, and the result the body gives."
    after "record_finders"

    stands_on "activerecord",
      "lib/active_record/persistence.rb" => [
        "ActiveRecord::Persistence#update: assign_attributes(attributes)",
        "ActiveRecord::Persistence#update: save",
        "ActiveRecord::Persistence#update!: save!",
        "ActiveRecord::Persistence#save: create_or_update(**options, &block)",
        "ActiveRecord::Persistence#save: false",
        "ActiveRecord::Persistence#save!: create_or_update(**options, &block) || raise(RecordNotSaved.new(\"Failed to save the record\", self))",
        "ActiveRecord::Persistence#create_or_update: result != false",
        "ActiveRecord::Persistence#update_column: update_columns(name => value, touch: touch)",
        "ActiveRecord::Persistence#update_columns: affected_rows == 1",
        "ActiveRecord::Persistence#increment: self",
        "ActiveRecord::Persistence#increment!: increment(attribute, by)",
        "ActiveRecord::Persistence#increment!: self",
        "ActiveRecord::Persistence#decrement: increment(attribute, -by)",
        "ActiveRecord::Persistence#decrement!: increment!(attribute, -by, touch: touch)",
        "ActiveRecord::Persistence#toggle: self",
        "ActiveRecord::Persistence#toggle!: toggle(attribute).update_attribute(attribute, self[attribute])",
        "ActiveRecord::Persistence#update_attribute: save(validate: false)",
        "ActiveRecord::Persistence#destroy!: destroy || _raise_record_not_destroyed",
        "ActiveRecord::Persistence#destroy: freeze"
      ],
      "lib/active_record/core.rb" => ["ActiveRecord::Core#freeze: self"],
      "lib/active_record/suppressor.rb" => [
        "ActiveRecord::Suppressor#save: Suppressor.registry[self.class.name] ? true : super",
        "ActiveRecord::Suppressor#save!: Suppressor.registry[self.class.name] ? true : super"
      ],
      "lib/active_record/validations.rb" => [
        "ActiveRecord::Validations#save: perform_validations(options) ? super : false",
        "ActiveRecord::Validations#save!: perform_validations(options) ? super : raise_validation_error"
      ],
      "lib/active_record/transactions.rb" => [
        "ActiveRecord::Transactions#save: with_transaction_returning_status { super }",
        "ActiveRecord::Transactions#save!: with_transaction_returning_status { super }",
        "ActiveRecord::Transactions#with_transaction_returning_status: status = yield",
        "ActiveRecord::Transactions#destroy: with_transaction_returning_status { super }"
      ],
      "lib/active_record/callbacks.rb" => [
        "ActiveRecord::Callbacks#increment!: touch ? _run_touch_callbacks { super } : super",
        "ActiveRecord::Callbacks#create_or_update: _run_save_callbacks { super }",
        "ActiveRecord::Callbacks#destroy: return true if @_destroy_callback_already_called",
        "ActiveRecord::Callbacks#destroy: _run_destroy_callbacks { super }",
        "ActiveRecord::Callbacks#destroy: false"
      ]
    stands_on "activemodel",
      "lib/active_model/attribute_assignment.rb" => [
        "ActiveModel::AttributeAssignment#assign_attributes: return if new_attributes.empty?",
        "ActiveModel::AttributeAssignment#assign_attributes: _assign_attributes(sanitize_for_mass_assignment(new_attributes))"
      ]
    at_run_time "the model's validations and save callbacks",
      free: "a failed validation or a halted callback makes save false and save! raise, and a callback that raises ActiveRecord::Rollback makes both give nil, which the types say: update and toggle! give a bool or nil, update! true or nil"
    at_run_time "the model's destroy callbacks", free: "a halted callback, or one that raises ActiveRecord::Rollback, makes destroy false or nil and destroy! raise; " \
      "a destroy that runs while the same record's destroy callbacks run gives true, which the type of destroy! holds beside the record"
    at_run_time "@_destroy_callback_already_called", free: "it is true only while the record's own destroy callbacks run, where destroy gives true"
    at_run_time "the classes Suppressor.registry suppresses", free: "a suppressed class makes save and save! give true, which bool and true hold"
    at_run_time "the rows an update of columns finds", free: "update_columns gives whether it wrote one row, a bool either way"
    # It runs each method on a record of a table of its own in memory,
    # with a failed validation for update and update!, and on a row that
    # is gone for update_columns.
    observed_by "record_persistence_conformance"
    assumes "a record answers these methods with Active Record's own defs: the gem withholds the type where the app holds another, " \
            "and the type of update, update!, and toggle! falls with save and save!"

    SAVE = ["ActiveRecord::Suppressor#save", "ActiveRecord::Transactions#save", "ActiveRecord::Validations#save", "ActiveRecord::Persistence#save",
      "ActiveRecord::Callbacks#create_or_update", "ActiveRecord::Persistence#create_or_update"].freeze
    SAVE_BANG = ["ActiveRecord::Suppressor#save!", "ActiveRecord::Transactions#save!", "ActiveRecord::Validations#save!", "ActiveRecord::Persistence#save!",
      "ActiveRecord::Callbacks#create_or_update", "ActiveRecord::Persistence#create_or_update"].freeze
    ASSIGN = "ActiveModel::AttributeAssignment#assign_attributes"
    WRAP = "ActiveRecord::Transactions#with_transaction_returning_status"
    INCREMENT = ["ActiveRecord::Callbacks#increment!", "ActiveRecord::Persistence#increment!", "ActiveRecord::Persistence#increment"].freeze

    # Each method: the module whose def answers on a record, the result
    # the body gives, and the defs it stands on.
    METHODS = {
      "update" => ["ActiveRecord::Persistence", "bool?", ["ActiveRecord::Persistence#update", ASSIGN, WRAP, *SAVE]],
      "update!" => ["ActiveRecord::Persistence", "true?", ["ActiveRecord::Persistence#update!", ASSIGN, WRAP, *SAVE_BANG]],
      "assign_attributes" => ["ActiveModel::AttributeAssignment", "void", [ASSIGN]],
      "update_columns" => ["ActiveRecord::Persistence", "bool", ["ActiveRecord::Persistence#update_columns"]],
      "update_column" => ["ActiveRecord::Persistence", "bool", ["ActiveRecord::Persistence#update_column", "ActiveRecord::Persistence#update_columns"]],
      "increment" => ["ActiveRecord::Persistence", "::%{model}", ["ActiveRecord::Persistence#increment"]],
      "decrement" => ["ActiveRecord::Persistence", "::%{model}", ["ActiveRecord::Persistence#decrement", "ActiveRecord::Persistence#increment"]],
      "toggle" => ["ActiveRecord::Persistence", "::%{model}", ["ActiveRecord::Persistence#toggle"]],
      "increment!" => ["ActiveRecord::Callbacks", "::%{model}", INCREMENT],
      "decrement!" => ["ActiveRecord::Persistence", "::%{model}", ["ActiveRecord::Persistence#decrement!", *INCREMENT]],
      "toggle!" => ["ActiveRecord::Persistence", "bool?",
        ["ActiveRecord::Persistence#toggle!", "ActiveRecord::Persistence#toggle", "ActiveRecord::Persistence#update_attribute", *SAVE]]
    }.freeze

    # The type of each takes untyped parameters, (?): its arguments are
    # the registry's entry of its name for the model, which the gem builds
    # from the model's writers or columns. The contract holds the result,
    # which the registry's entry must give.
    METHODS.each do |name, (answered_by, result, by)|
      gives "%{model}##{name}", "(?) -> #{result}", by:, expands: "models", answered_by:, registry: name
    end

    # save and save! have no registry entry: they take the options of a
    # save, untyped, and a block that Active Record yields the record to.
    # update, update!, and toggle! stand on Suppressor's def of the same
    # name, so where the app answers save with another def, they fall
    # with it (Contracts.withdrawn).
    gives "%{model}#save", "(**untyped) ?{ (untyped) -> untyped } -> bool?", by: [*SAVE, WRAP], expands: "models", answered_by: "ActiveRecord::Suppressor"
    gives "%{model}#save!", "(**untyped) ?{ (untyped) -> untyped } -> true?", by: [*SAVE_BANG, WRAP], expands: "models", answered_by: "ActiveRecord::Suppressor"

    # destroy! has no registry entry: it takes no argument, and gives what
    # destroy gives where that is not false or nil, which is the record
    # Persistence#destroy freezes, or true where the record's own destroy
    # callbacks run it again.
    DESTROY = ["ActiveRecord::Persistence#destroy!", "ActiveRecord::Transactions#destroy", "ActiveRecord::Callbacks#destroy", "ActiveRecord::Persistence#destroy",
      "ActiveRecord::Core#freeze", WRAP].freeze
    gives "%{model}#destroy!", "() -> (::%{model} | true)", by: DESTROY, expands: "models", answered_by: "ActiveRecord::Persistence"

    def self.write(page)
      page.observed
      nil
    end

    # RecordPersistence.lean holds the result each shipped type writes to
    # the result the model of the bodies gives. The contract writes no
    # signature of its own, so the types are read from `gives`.
    RESULTS = { "bool?" => ".boolOrNil", "true?" => ".trueOrNil", "bool" => ".bool", "::%{model}" => ".record",
                "(::%{model} | true)" => ".recordOrTrue", "void" => ".void" }.freeze

    def self.certify(lean, _report, _signatures)
      rows = gives.map do |given|
        name = given.fetch(:method).delete_prefix("%{model}#")
        lean.tuple(lean.string(name), RESULTS.fetch(given.fetch(:type)[/.*-> (.+)\z/, 1].to_s, ".other"))
      end
      lean.decide "agrees", lean.list(rows), about: "Each shipped result is the one the bodies give: a bool or nil for save, true or nil for save!, the record or true for destroy!."
    end

    def self.examples(_probe, _report) = nil
  end
end

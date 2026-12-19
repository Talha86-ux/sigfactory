# frozen_string_literal: true

# The contract of the callbacks that run before a record's row is
# written. README.md beside this file says what it stands on.
#
# It writes no signature. It names the code that can run on a record
# whose row is not written yet, or holds other values than the record:
# each callback of those chains, each writer that the model's own code
# defines, and initialize, with what they reach through calls on self
# (contracts/unsaved_code.rb). The pipeline then makes the checker read
# self in that code as a record that may not be saved yet, where a kept
# nil is real (pipeline/saved_world.rb).
#
# Boundary: this file reads the rows of a booted copy on the models and
# the application's files. It loads no gem;
# unsaved_callbacks_conformance.rb saves a record with a callback of
# each kind on the bundle's own Active Record.

require_relative "../../../contract"
require_relative "../../../unsaved_code"

module Contracts
  class UnsavedCallbacks < Contract
    about "The validate, validation, save, create, and update callbacks before the write, and the initialize callbacks, run on a record whose row is not written yet or holds other values: the code they reach can see a nil that a saved record does not give."
    # It reads the facts of the models and the files, which stand before
    # the first place, and no signature.
    after "with_application"

    stands_on "activerecord",
      "lib/active_record/validations.rb" => ["ActiveRecord::Validations#save: perform_validations(options) ? super : false",
        "ActiveRecord::Validations#save!: perform_validations(options) ? super : raise_validation_error",
        "ActiveRecord::Validations#perform_validations: options[:validate] == false || valid?(options[:context])"],
      "lib/active_record/callbacks.rb" => ["ActiveRecord::Callbacks#create_or_update: _run_save_callbacks { super }",
        "ActiveRecord::Callbacks#_create_record: _run_create_callbacks { super }",
        "ActiveRecord::Callbacks#_update_record: _run_update_callbacks { record_update_timestamps { super } }"],
      "lib/active_record/persistence.rb" => ["ActiveRecord::Persistence#create_or_update: result = new_record? ? _create_record(&block) : _update_record(&block)",
        "ActiveRecord::Persistence#_create_record: @new_record = false",
        "ActiveRecord::Persistence#_update_record: affected_rows = _update_row(attribute_names)"],
      "lib/active_record/core.rb" => ["ActiveRecord::Core#initialize: _run_initialize_callbacks",
        "ActiveRecord::Core#init_with_attributes: _run_initialize_callbacks"]
    stands_on "activemodel",
      "lib/active_model/validations.rb" => ["ActiveModel::Validations#valid?: run_validations!",
        "ActiveModel::Validations#run_validations!: _run_validate_callbacks"],
      "lib/active_model/validations/callbacks.rb" => ["ActiveModel::Validations::Callbacks#run_validations!: _run_validation_callbacks { super }"]
    at_run_time "__callbacks", assumed: "the chains hold the callbacks that the booted copy listed: a callback that code adds after the boot is not in the walk"
    at_run_time "options[:validate]", assumed: "a save with validate: false runs no validation; the walk keeps the validation callbacks, so it names more code than runs, never less"
    # It saves and updates a record with a callback of each kind on a
    # table of its own, and hands over the chains and kinds that ran
    # before the row was written.
    observed_by "unsaved_callbacks_conformance"
    assumes "A call on self reaches the method that the booted copy says the model defines: code that sends a computed name, or a method that a module adds after the boot, is not followed",
      "A callback whose filter is another object, such as a validator, runs its own code with the record as an argument; the walk does not follow it"

    CHAINS = %w[initialize validation validate save create update].freeze
    KINDS = %w[before around after].freeze

    # Lean decides the chains the conformance saw run before the write
    # against the model of the save. A chain or kind the model does not
    # hold is decoded as `.other`, which Lean refuses.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations").fetch("chains").map do |chain, kind|
        lean.tuple(CHAINS.include?(chain) ? ".#{chain}" : ".other", KINDS.include?(kind) ? ".#{kind}" : ".other")
      end
      lean.decide "agrees", lean.list(seen), about: "The callbacks seen before the write are the validation callbacks, the initialize callbacks, and the before and around callbacks of save, create, and update."
    end

    def self.write(page)
      models = page.report.fetch(:models).select { _1[:hooks] }
      return if models.empty?
      seen = page.observed.fetch("chains")
      # A contract that adds no signature is not held to its premises when
      # its page is read back, so it asks for them here: the run stops
      # when a marker line does not stand on the lock.
      page.sources
      rows = models.map do |model|
        hooks = model.fetch(:hooks).select { seen.include?([_1.fetch("chain"), _1.fetch("kind")]) }
        { owner: model.fetch(:owner), hooks:, defined: model.fetch(:defined) }
      end
      reached = UnsavedCode.reached(page.files, rows)
      page.note(chains: seen, reached: reached.map(&:to_h))
    end
  end
end

# frozen_string_literal: true

# The contract of a model's errors: ActiveModel::Validations#errors gives
# the record's ActiveModel::Errors, and never nil. README.md beside this
# file says what it stands on.
#
# Boundary: this file writes signatures and names what the conformance
# must see. It loads no gem of the application;
# model_errors_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class ModelErrors < Contract
    about "A model's errors: ActiveModel::Validations#errors gives the record's ActiveModel::Errors, never nil."
    after "flash_and_session"

    # errors keeps its value in @errors and builds an Errors there when it
    # finds none. The library's other writes of @errors put nil there, so
    # the next read builds a new one.
    stands_on "activemodel",
      "lib/active_model/validations.rb" => [
        "ActiveModel::Validations#errors: @errors ||= Errors.new(self)",
        "ActiveModel::Validations#initialize_dup: @errors = nil",
        "ActiveModel::Validations#init_internals: @errors = nil"
      ]
    at_run_time "@errors", assumed: "only the library writes a record's @errors: errors builds an ActiveModel::Errors there, " \
      "and initialize_dup and init_internals put nil there, which the next read replaces"
    # It reads errors on a model, on a plain Active Model object, after
    # dup, and after reload.
    observed_by "model_errors_conformance"
    assumes "no gem writes a record's @errors; the gem withholds the type where a checked file of the application writes it on an object that is not plain"

    TYPE = "() -> ::ActiveModel::Errors"
    gives "ActiveModel::Validations#errors", TYPE,
      by: ["ActiveModel::Validations#errors", "ActiveModel::Validations#initialize_dup", "ActiveModel::Validations#init_internals"],
      keeps: "@errors"

    def self.write(page)
      page.observed(**SEEN)
      return unless page.text.match?(/^module ::ActiveModel::Validations\b/)

      page.add("module ::ActiveModel::Validations\n  def errors: #{TYPE}\nend\n")
    end

    # What the conformance must see: the class of errors on a new model, on
    # a plain Active Model object, on a dup and on its original after a
    # read, and after reload; and whether the dup's errors is the
    # original's.
    SEEN = {
      "classes" => ["ActiveModel::Errors", "ActiveModel::Errors", "ActiveModel::Errors", "ActiveModel::Errors", "ActiveModel::Errors"],
      "dup_shares" => false
    }.freeze

    def self.examples(probe, _report)
      probe.with(ruby: "class ErrorsHolder\n  include ActiveModel::Validations\nend\n",
        rbs: "class ErrorsHolder\n  include ::ActiveModel::Validations\nend\n")
      probe.accepts "holder.errors", holder: "::ErrorsHolder", as: "::ActiveModel::Errors"
      probe.refuses "holder.errors", holder: "::ErrorsHolder", as: "nil"
    end
  end
end

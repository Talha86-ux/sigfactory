# frozen_string_literal: true

# The contract of ActiveModel::Errors#add: it makes an ActiveModel::Error
# for the attribute and the type, appends it to the errors, and gives it.
# With `strict:` it raises instead, so a call that returns gives the
# error. README.md beside this file says what it stands on.
#
# Boundary: this file writes no signature of its own: the gem ships the
# type. It loads no gem; error_add_conformance.rb loads Active Model.

require_relative "../../../contract"

module Contracts
  class ErrorAdd < Contract
    about "ActiveModel::Errors#add gives the ActiveModel::Error it appended."
    after "model_errors"

    stands_on "activemodel",
      "lib/active_model/errors.rb" => [
        "ActiveModel::Errors#add: error = Error.new(@base, attribute, type, **options)",
        "ActiveModel::Errors#add: raise exception, error.full_message",
        "ActiveModel::Errors#add: @errors.append(error)",
        "ActiveModel::Errors#add: error"
      ]
    at_run_time "ActiveModel::Error", free: "the constant Error in the body is ActiveModel::Error, which Active Model defines and a record never replaces"
    observed_by "error_add_conformance"
    assumes "no code of the app reopens ActiveModel::Errors to define add; the gem withholds the type where the booted app shows another def"

    gives "ActiveModel::Errors#add", "(untyped attribute, ?untyped type, **untyped options) -> ::ActiveModel::Error",
      by: ["ActiveModel::Errors#add"]

    # What the conformance must see: the class each call gave, and
    # whether it is the error the record now holds last.
    SEEN = { "plain" => ["ActiveModel::Error", true], "typed" => ["ActiveModel::Error", true], "message" => ["ActiveModel::Error", true], "strict" => "raised" }.freeze

    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
    end

    # ErrorAdd.lean holds the class of each result the conformance saw to
    # the class Error.new makes, and to the class the type the gem ships
    # returns. The contract writes no signature of its own, so the type
    # is read from `gives`.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      written = gives.first.fetch(:type)[/-> (.+)\z/, 1].to_s.delete_prefix("::")
      rows = SEEN.keys.reject { _1 == "strict" }.map do |name|
        given, last = seen.fetch(name)
        lean.tuple(lean.string(given.to_s), last == true ? "true" : "false")
      end
      lean.decide "agrees", lean.list(rows), lean.string(seen.fetch("strict").to_s), lean.string(written),
        about: "Each add that returned gave the ActiveModel::Error it appended, the type the gem ships, and strict: raised."
    end

    def self.examples(probe, _report)
      rbs = "module ActiveModel\n  class Error\n  end\n  class Errors\n    def add: (untyped attribute, ?untyped type, **untyped options) -> ::ActiveModel::Error\n  end\nend\n"
      probe.with(ruby: "", rbs:)
      probe.accepts "errors.add(:label)", errors: "::ActiveModel::Errors", as: "::ActiveModel::Error"
      probe.accepts "errors.add(:label, :blank, message: \"is missing\")", errors: "::ActiveModel::Errors", as: "::ActiveModel::Error"
      probe.refuses "errors.add(:label).upcase", errors: "::ActiveModel::Errors", because: "Ruby::NoMethod"
    end
  end
end

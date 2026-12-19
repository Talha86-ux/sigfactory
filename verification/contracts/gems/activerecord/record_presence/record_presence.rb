# frozen_string_literal: true

require_relative "../../../contract"

module Contracts
  class RecordPresence < Contract
    about "The two Active Record core predicates return opposite literals for every record."
    after "core_ext"
    FILE = "lib/active_record/core.rb"
    stands_on "activerecord", "lib/active_record/core.rb" => ["ActiveRecord::Core#present?: true", "ActiveRecord::Core#blank?: false"]
    at_run_time "the receiver", free: "neither literal body reads a record attribute or calls a method"
    observed_by "record_presence_conformance"
    assumes "dispatch reaches the reviewed ActiveRecord::Core body with no intervening override"
    gives "ActiveRecord::Core#present?", "() -> true", by: ["ActiveRecord::Core#present?"]
    gives "ActiveRecord::Core#blank?", "() -> false", by: ["ActiveRecord::Core#blank?"]

    def self.write(page)
      page.observed(gave: [true, false], files: [FILE, FILE])
      page.add("module ::ActiveRecord::Core\n  def present?: () -> true\n  def blank?: () -> false\nend\n")
    end

    # RecordPresence.lean holds what the two calls gave to the literal
    # bodies, and the written returns to the literal types.
    def self.certify(lean, report, signatures)
      gave = report.fetch("observations").fetch("gave")
      written = %w[present? blank?].map { signatures.returns("ActiveRecord::Core", _1).to_s }
      lean.decide "agrees", lean.list(gave.map { _1 == true ? "true" : "false" }), lean.list(written.map { lean.string(_1) }),
        about: "present? gave true and blank? false, as the written signatures say."
    end

    def self.examples(probe, _report)
      probe.accepts "record.present?", record: "::ActiveRecord::Core", as: "true"
      probe.accepts "record.blank?", record: "::ActiveRecord::Core", as: "false"
      probe.refuses "record.present?", record: "::ActiveRecord::Core", as: "false"
      probe.refuses "record.blank?(1)", record: "::ActiveRecord::Core", as: "false", because: "Ruby::UnexpectedPositionalArgument"
    end
  end
end

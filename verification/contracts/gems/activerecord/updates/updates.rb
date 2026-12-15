# frozen_string_literal: true

# The contract of update and update! with the keyword sets the source
# calls them with: for each model that supports one such set, each call
# takes those keywords with the column types and gives the save's status,
# and Time.current gives a Time or a TimeWithZone. README.md beside this
# file says what it stands on.
#
# Boundary: this file reads the checked files and the models of the
# report, and writes signatures. It loads no gem; updates_conformance.rb
# runs the methods on the bundle's own Active Record.

require_relative "../../../contract"
# The keyword sets and the signatures they give, which the migration check
# reads as well.
require_relative "update_keyword_sets"

module Contracts
  class Updates < Contract
    about "update and update! with a keyword set that the source uses and one model supports take those keywords with the column types and give the save's status; Time.current gives a Time or a TimeWithZone."
    # Where the chain typed these calls: after the finders and fixtures,
    # before the association predicates.
    after "flow"

    at_run_time "ActiveRecord.default_transaction_isolation_level", free: "Isolation can change whether the transaction succeeds. The wrapper still returns its status on a normal return."
    at_run_time "connection.transaction_open? and transactional callbacks", assumed: "The save runs without an enclosing transaction and callbacks follow the usual rollback rules."
    at_run_time "Time.zone", free: "With a zone current returns a zoned time. Without one it returns a Time. Both are in the result."

    stands_on "activerecord",
      "lib/active_record/persistence.rb" => ["def update(attributes)", "def update!(attributes)", "assign_attributes(attributes)"],
      "lib/active_record/transactions.rb" => ["status = nil", "status = yield", "raise ActiveRecord::Rollback unless status"]
    stands_on "activesupport",
      "lib/active_support/core_ext/time/calculations.rb" => ["::Time.zone ? ::Time.zone.now : ::Time.now"]
    # It runs update and update! on a valid and an invalid record, and
    # Time.current with and without a zone, and writes a DateTime into a
    # datetime column.
    observed_by "updates_conformance"
    assumes "The syntax identifies keyword sets only, not the actual receiver",
      "Standard setters, validated primitive inputs and ordinary Rails save behavior",
      "No enclosing transaction or application overrides"

    # A false fact is no error: the contract then leaves ::DateTime out of
    # the datetime columns.
    def self.write(page)
      datetime = page.observed["datetime_write"] == true
      added, notes = UpdateKeywordSets.render(page.files, page.report, "", datetime:)
      # The write probe of the chain reads the signatures, an empty list too.
      page.note(calls: notes.fetch(:calls), signatures: notes.fetch(:signatures))
      page.add(added)
    end

    # Each keyword set the contract typed: the call gives the status, and
    # a status with the nil taken away is refused.
    def self.examples(probe, report)
      report.fetch("signatures").each do |row|
        args = row.fetch("args").to_h { |arg| arg.split(": ", 2) }
        values = args.each_key.with_index.to_h { |_, i| [:"a#{i}", args.values[i]] }
        call = "x.#{row.fetch('name')}(#{args.keys.each_with_index.map { |key, i| "#{key}: a#{i}" }.join(', ')})"
        status = row.fetch("status")
        probe.accepts call, x: "::#{row.fetch('owner')}", **values, as: status
        probe.refuses call, x: "::#{row.fetch('owner')}", **values, as: status.delete_suffix("?")
      end
    end

    STATUSES = { "bool?" => ".boolOrNil", "true?" => ".trueOrNil" }.freeze

    # Each written overload of update and update! of a model the report
    # typed: its status admits exactly the normal results of one save.
    def self.certify(lean, report, signatures)
      report.fetch("signatures").map { _1.values_at("owner", "name") }.uniq.each do |owner, name|
        signatures.methods("::#{owner}", name, kind: :instance).flat_map(&:overloads).each do |overload|
          status = STATUSES.fetch(overload.method_type.type.return_type.to_s, ".other")
          lean.decide "statusWritten", name == "update!", status,
            about: "::#{owner}##{name}: the status gives each normal result of the save, and no other"
        end
      end
    end
  end
end

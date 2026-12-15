# frozen_string_literal: true

# The contract of `ActiveJob.perform_all_later`: it gives nil, whether the adapter took each job, refused it
# with an EnqueueError, or held it until a transaction commits. It stands
# on the method that Active Record's transaction hook prepends. README.md
# beside this file says what it stands on.
#
# Boundary: this file reads what the conformance saw, and writes
# signatures. It loads no gem of the application;
# perform_all_later_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class PerformAllLater < Contract
    about "ActiveJob.perform_all_later gives nil."
    after "reader_expressions"

    # The method an application calls is the one the transaction hook
    # prepends to ActiveJob: it ends in nil whatever the locked method of
    # active_job.rb behind it gives. That method is no premise: the check
    # of the active definitions takes a prepended module as one that
    # displaced it, even when the module's own body is reviewed.
    stands_on "activejob",
      "lib/active_job/enqueue_after_transaction_commit.rb" => ["def included(base)", "ActiveJob.singleton_class.prepend(ActiveJobMethods)",
        "def perform_all_later(*jobs)", "deferred_jobs, immediate_jobs = jobs.partition { |job| job.class.enqueue_after_transaction_commit }",
        "ActiveRecord.after_all_transactions_commit { super(deferred_jobs) } if deferred_jobs.any?"]
    at_run_time "the ancestors of ActiveJob's singleton class",
      assumed: "Active Record loads, so the Rails initializer includes the transaction hook in ActiveJob::Base and its module answers first"
    at_run_time "the queue adapter of each job", free: "each adapter gets its jobs, and the call gives nil whatever the adapter answers"
    at_run_time "enqueue_after_transaction_commit of each job's class",
      free: "it chooses when a job is handed to its adapter, and the call gives nil either way"
    # It calls the method on the bundle's own Active Job, with Active
    # Record loaded as an application loads it, and an adapter that takes
    # or refuses each job.
    observed_by "perform_all_later_conformance"
    assumes "no file of the application redefines ActiveJob.perform_all_later"

    # What each case of the conformance gave: a job the adapter took, one it
    # refused, jobs in nested arrays, and a job held for a commit.
    RESULTS = { "taken" => nil, "refused" => nil, "nested" => nil, "held" => nil }.freeze
    # What the jobs show after the call: the refused job keeps its error,
    # the nested ones are all enqueued, and the held one reaches its
    # adapter only once the transaction commits.
    JOBS = { "refused_error" => "ActiveJob::EnqueueError", "nested_enqueued" => 3, "held" => [0, 1] }.freeze

    def self.write(page)
      page.observed(results: RESULTS, jobs: JOBS)
      # The jobs stay untyped: an application with no job class of its own
      # has no signature of ActiveJob::Base to name.
      page.add(<<~RBS)
        module ::ActiveJob
          def self.perform_all_later: (*untyped) -> nil
        end
      RBS
    end

    def self.examples(probe, _report)
      probe.accepts "::ActiveJob.perform_all_later([])", as: "nil"
      probe.refuses "::ActiveJob.perform_all_later([])", as: "::Integer"
    end

    # Each case the conformance ran gave the kind the model gives, and the
    # written return type is that kind.
    def self.certify(lean, report, signatures)
      kind = ->(value) { value.nil? ? ".nilValue" : ".other" }
      observed = lean.list(report.fetch("observations").fetch("results").values.map { kind.(_1) })
      written = signatures.returns("ActiveJob", :perform_all_later, kind: :singleton)
      lean.decide "accepts", observed, written == "nil" ? ".nilValue" : ".other",
        about: "The written perform_all_later against what the conformance saw."
    end
  end
end

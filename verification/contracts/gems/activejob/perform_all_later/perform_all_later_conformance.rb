# frozen_string_literal: true

# Calls ActiveJob.perform_all_later on the bundle's own Active Job, with
# Active Record loaded and its transaction hook included as the Rails
# initializer includes it, in a database in memory of its own: a job the
# adapter takes, one it refuses with an EnqueueError, jobs in nested
# arrays, and a job held until a transaction commits. It hands the
# contract what each call gave and what the jobs show after it. It loads
# no application.

require_relative "../../../conformance"

Contracts::Conformance.run("perform_all_later", application: false, plan: :required) do |check|
  require "active_record"
  require "active_job"

  ActiveJob::Base.include(ActiveJob::EnqueueAfterTransactionCommit)
  ActiveJob::Base.logger = Logger.new(nil)
  ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")

  # An adapter with no enqueue_all, so the locked body hands it each job,
  # that refuses a job whose argument says so.
  adapter = Class.new(ActiveJob::QueueAdapters::AbstractAdapter) do
    attr_reader :jobs

    def self.name = "PerformAllLaterAdapter"

    def initialize = @jobs = []

    def enqueue(job)
      raise ActiveJob::EnqueueError, "refused" if job.arguments == ["refuse"]
      @jobs << job
    end

    def enqueue_at(job, _timestamp) = enqueue(job)
  end.new
  job = Class.new(ActiveJob::Base) do
    def self.name = "PerformAllLaterJob"
    def perform(*) = nil
  end
  job.queue_adapter = adapter
  held = Class.new(job) do
    def self.name = "PerformAllLaterHeldJob"
    self.enqueue_after_transaction_commit = true
  end

  root = Gem.loaded_specs.fetch("activejob").full_gem_path
  check.holds("the call reaches the transaction hook and then the locked body") do
    called = ActiveJob.method(:perform_all_later)
    [called, called.super_method].map { File.realpath(_1.source_location.first) } ==
      %w[lib/active_job/enqueue_after_transaction_commit.rb lib/active_job.rb].map { File.realpath(File.join(root, _1)) }
  end

  seen = check.observing do
    taken = ActiveJob.perform_all_later(job.new("take"))
    refused_job = job.new("refuse")
    refused = ActiveJob.perform_all_later(refused_job)
    before = adapter.jobs.size
    nested = ActiveJob.perform_all_later(job.new("one"), [job.new("two"), [job.new("three")]])
    nested_enqueued = adapter.jobs.size - before
    counts = []
    held_result = nil
    ActiveRecord::Base.transaction do
      before = adapter.jobs.size
      held_result = ActiveJob.perform_all_later(held.new("later"))
      counts << adapter.jobs.size - before
    end
    counts << adapter.jobs.size - before
    check.holds("a refused job keeps its error and the call goes on") { refused_job.enqueue_error.is_a?(ActiveJob::EnqueueError) }
    { results: { taken:, refused:, nested:, held: held_result },
      jobs: { refused_error: refused_job.enqueue_error.class.name, nested_enqueued:, held: counts } }
  end
  check.saw(**seen)
end

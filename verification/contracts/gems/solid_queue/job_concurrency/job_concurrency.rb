# frozen_string_literal: true

# The keyword list of a job's concurrency limit. The conformance checks
# the loaded hook. This file reads only locked text and its observations.

require_relative "../../../contract"
require "readers/class_body"

module Contracts
  class JobConcurrency < Contract
    about "Solid Queue gives jobs a concurrency limit with a required key and four optional settings."
    after "reader_expressions"

    stands_on "solid_queue", "lib/active_job/concurrency_controls.rb" => [
      "self.concurrency_key = key", "self.concurrency_limit = to", "self.concurrency_group = group",
      "self.concurrency_duration = duration",
      "self.concurrency_on_conflict = on_conflict.presence_in(CONCURRENCY_ON_CONFLICT_BEHAVIOUR) || :block"
    ]
    stands_on "solid_queue", { "lib/solid_queue/engine.rb" => [] } do |source|
      {} if hook?(source)
    end
    derives "the initializer includes ActiveJob::ConcurrencyControls on the active_job load hook"
    at_run_time "the active_job hook and the class method it installs",
      guarded: "the conformance checks the loaded base, the included module and the owner of the method"
    at_run_time "the default group, duration and conflict policy",
      free: "their values do not change the keywords, and the result stays untyped"
    observed_by "job_concurrency_conformance", on: :application
    assumes "the application does not replace the concurrency settings after boot"

    def self.hook?(source)
      body = ClassBody.find(source, "SolidQueue::Engine")&.body
      return false unless body.is_a?(Prism::StatementsNode)
      body.body.any? do |node|
        next false unless node.is_a?(Prism::CallNode) && !node.receiver && node.name == :initializer
        statements(node).any? do |hook|
          hook.is_a?(Prism::CallNode) && hook.receiver&.slice == "ActiveSupport" && hook.name == :on_load &&
            hook.arguments&.arguments&.map(&:slice) == [":active_job"] &&
            statements(hook).any? { _1.is_a?(Prism::CallNode) && _1.slice == "include ActiveJob::ConcurrencyControls" }
        end
      end
    end

    def self.statements(call)
      block = call.block
      block.is_a?(Prism::BlockNode) && block.body.is_a?(Prism::StatementsNode) ? block.body.body : []
    end

    TYPE = "(key: untyped, ?to: untyped, ?group: untyped, ?duration: untyped, ?on_conflict: untyped) -> untyped"

    def self.write(page)
      seen = page.observed
      page.stop("the job hook did not install the class method") unless seen["installed"] == true
      page.observed(required: ["key"], optional: %w[to group duration on_conflict], settings: true)
      # The job hook can run even when no earlier contract declared the namespace.
      page.add(<<~RBS)
        module ::ActiveJob
          class Base
            def self.limits_concurrency: #{TYPE}
          end
        end
      RBS
    end

    def self.examples(probe, _report)
      probe.accepts '::ActiveJob::Base.limits_concurrency(key: "parcel", to: 2)', as: "void"
      probe.refuses '::ActiveJob::Base.limits_concurrency(key: "parcel", count: 2)', because: "Ruby::UnexpectedKeywordArgument"
    end

    def self.certify(lean, report, signatures)
      seen = report.fetch("observations")
      written = signatures.overloads("ActiveJob::Base", :limits_concurrency, kind: :singleton)
      lean.decide "accepts", seen.fetch("installed").to_s, seen.fetch("settings").to_s,
        lean.words(seen.fetch("required")), lean.words(seen.fetch("optional")), lean.list(written.map { lean.string(_1) }),
        about: "The loaded job method and the keywords a call can pass."
    end
  end
end

# frozen_string_literal: true

# Observe the load hook on the booted job base. Only an anonymous job
# receives settings. No job is queued and no application record is read.

require_relative "../../../conformance"

Contracts::Conformance.run("job_concurrency", plan: :required) do |check|
  base = ActiveJob::Base
  loaded = ActiveSupport.instance_variable_get(:@loaded) || {}
  unless loaded.fetch(:active_job, []).include?(base) && defined?(ActiveJob::ConcurrencyControls) &&
      base.include?(ActiveJob::ConcurrencyControls) && base.respond_to?(:limits_concurrency) &&
      base.method(:limits_concurrency).owner == ActiveJob::ConcurrencyControls::ClassMethods
    next check.saw(installed: false)
  end

  job = Class.new(base)
  method = job.method(:limits_concurrency)
  check.holds("the method takes only keywords") { method.parameters.all? { |kind, _| %i[keyreq key].include?(kind) } }
  check.observing do
    job.limits_concurrency(key: "parcel", to: 2, group: "shop", duration: 30, on_conflict: :discard)
  end
  settings = [job.concurrency_key, job.concurrency_limit, job.concurrency_group, job.concurrency_duration, job.concurrency_on_conflict]
  check.saw(installed: true, required: method.parameters.filter_map { |kind, name| name if kind == :keyreq },
    optional: method.parameters.filter_map { |kind, name| name if kind == :key }, settings: settings == ["parcel", 2, "shop", 30, :discard])
end

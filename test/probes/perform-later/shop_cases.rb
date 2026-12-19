# A job class that replaces new, job_or_instantiate, or enqueue changes
# what perform_later returns: another job, or nil when enqueue gives nil.
# Each value is what a run of Active Job 8.1 showed, with the test adapter
# (Instance in bin/probe for a job). J6 is the control.
# [name, nil, run-time value, target]
OTHER_JOB = %w[
  OtherJob
  ActiveJob::Base
  ActiveJob::ExecutionState
  ActiveJob::Logging
  ActiveJob::Instrumentation
  ActiveJob::Exceptions
  ActiveJob::Callbacks
  ActiveSupport::Callbacks
  ActiveJob::Execution
  ActiveSupport::Rescuable
  ActiveJob::Enqueuing
  ActiveJob::QueuePriority
  ActiveJob::QueueName
  ActiveJob::QueueAdapter
  ActiveJob::Core
  Object
  ActiveSupport::Tryable
  Kernel
  BasicObject
].freeze
J6_JOB = %w[
  J6Job
  ActiveJob::Base
  ActiveJob::ExecutionState
  ActiveJob::Logging
  ActiveJob::Instrumentation
  ActiveJob::Exceptions
  ActiveJob::Callbacks
  ActiveSupport::Callbacks
  ActiveJob::Execution
  ActiveSupport::Rescuable
  ActiveJob::Enqueuing
  ActiveJob::QueuePriority
  ActiveJob::QueueName
  ActiveJob::QueueAdapter
  ActiveJob::Core
  Object
  ActiveSupport::Tryable
  Kernel
  BasicObject
].freeze
SHOP = {
  "write" => {
    "app/jobs/other_job.rb" => "class OtherJob < ActiveJob::Base\n  def perform(*) = nil\nend\n",
    "app/jobs/j1_job.rb" => "class J1Job < ActiveJob::Base\n  def self.new(*args) = OtherJob.new(*args)\n  def perform(*) = nil\nend\n",
    "app/jobs/j2_job.rb" => "class J2Job < ActiveJob::Base\n  def self.job_or_instantiate(*) = OtherJob.new\n  private_class_method :job_or_instantiate\n  def perform(*) = nil\nend\n",
    "app/jobs/j3_job.rb" => "class J3Job < ActiveJob::Base\n  def enqueue(*) = nil\n  def perform(*) = nil\nend\n",
    "app/jobs/j4_job.rb" => "class J4Job < ActiveJob::Base\n  class << self\n    def new(*) = OtherJob.new\n  end\n  def perform(*) = nil\nend\n",
    "app/jobs/fake_new.rb" => "module FakeNew\n  def new(*) = OtherJob.new\nend\n",
    "app/jobs/j5_job.rb" => "class J5Job < ActiveJob::Base\n  extend FakeNew\n  def perform(*) = nil\nend\n",
    "app/jobs/j6_job.rb" => "class J6Job < ActiveJob::Base\n  def perform(*) = nil\nend\n",
    "app/models/job_probe.rb" => (1..6).map { "  def self.p#{_1} = J#{_1}Job.perform_later(1)\n" }.join.then { "class JobProbe\n#{_1}end\n" }
  }
}.freeze
other = "Instance[#{OTHER_JOB.inspect}]"
CASES = [
  ["j1 own self.new", nil, other, "JobProbe.p1"],
  ["j2 own job_or_instantiate", nil, other, "JobProbe.p2"],
  ["j3 own enqueue gives nil", nil, "nil", "JobProbe.p3"],
  ["j4 new in class << self", nil, other, "JobProbe.p4"],
  ["j5 new from an extended module", nil, other, "JobProbe.p5"],
  ["j6 control", nil, "Instance[#{J6_JOB.inspect}]", "JobProbe.p6"]
].freeze

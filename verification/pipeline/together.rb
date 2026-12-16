# frozen_string_literal: true

# Runs checks that read none of each other's answers at the same time and
# gives their answers in order. It knows nothing of what a check reads or
# says; the chain and the contracts' probes hand it their checks.
require "etc"

module Pipeline
  module Together
    # The values of the jobs, in the order of the jobs. scarp checks in a
    # process of its own that uses one processor, so with scarp the jobs
    # run on threads, as many as the processors; Steep checks in this
    # process, so there they run one after another. The first job in
    # order that raised raises here, as it would have one by one.
    def self.run(jobs)
      # Loaded here, not at the top: the checker's files load Steep, and a
      # job that reads the contracts with no bundle, as the KPIs do, runs
      # no checks.
      require_relative "../../lib/sigfactory/scarp_project"
      return jobs.map(&:call) unless Sigfactory::ScarpProject.available?
      queue = Queue.new
      jobs.each_index { queue << _1 }
      queue.close
      results = Array.new(jobs.size)
      Array.new([Etc.nprocessors, jobs.size].min) do
        Thread.new do
          while (index = queue.pop)
            results[index] = begin
              [true, jobs[index].call]
            rescue Exception => e # rubocop:disable Lint/RescueException
              [false, e]
            end
          end
        end
      end.each(&:join)
      results.map { |ok, value| ok ? value : raise(value) }
    end
  end
end

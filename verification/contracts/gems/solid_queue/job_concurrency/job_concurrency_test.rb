# frozen_string_literal: true

# Check the hook and what its observation permits. No job or engine runs
# here. The certificate must reject a change to any part of the signature.

require "minitest/autorun"
require "hegel"
require_relative "../../../../application/portable"
require_relative "../../../contract_case"
require_relative "job_concurrency"

class JobConcurrencyTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  SOURCES = %w[lib/solid_queue/engine.rb lib/active_job/concurrency_controls.rb].to_h do |path|
    [path, { gem: "solid_queue-0.0.0", sha256: "a" * 64 }]
  end
  SEEN = { installed: true, settings: true, required: ["key"], optional: %w[to group duration on_conflict] }.freeze

  def test_only_the_job_hook_can_install_the_concern
    Hegel.test(test_cases: 30, seed: 12) do |tc|
      hook = tc.draw(sampled_from(%w[active_job active_record]))
      concern = tc.draw(sampled_from(%w[ConcurrencyControls Parcel]))
      guard = tc.draw(sampled_from(["", " if enabled"]))
      source = <<~RUBY_SOURCE
        class SolidQueue::Engine
          initializer "parcels" do
            ActiveSupport.on_load :#{hook} do
              include ActiveJob::#{concern}#{guard}
            end
          end
        end
      RUBY_SOURCE
      assert_equal hook == "active_job" && concern == "ConcurrencyControls" && guard.empty?,
        Contracts::JobConcurrency.hook?(source)
    end
  end

  def test_no_installation_writes_nothing
    text, report = written("job_concurrency", sources: SOURCES, seen: { installed: false })
    assert_empty text
    refute report[:written]
  end

  def test_each_setting_must_reach_the_job
    assert_raises(RuntimeError) { written("job_concurrency", sources: SOURCES, seen: SEEN.merge(settings: false)) }
  end

  def test_the_examples_need_no_earlier_job_declaration
    text, report = written("job_concurrency", sources: SOURCES, seen: SEEN)
    assert_equal 1, Contracts::JobConcurrency.probe(text, report)
  end

  def test_the_certificate_holds_only_for_the_observed_method
    text, report = written("job_concurrency", sources: SOURCES, seen: SEEN)
    assert_certificate(
      "the key made optional" => ["key:", "?key:"],
      "the group left out" => ["?group: untyped, ", ""],
      "a limit made required" => ["?to:", "to:"],
      "a result claimed" => ["-> untyped", "-> ::Integer"],
      "a method on job instances" => ["self.", ""]
    ) { |*change| certified("job_concurrency", report:, signatures: change.empty? ? text : text.sub(*change)) }
  end
end

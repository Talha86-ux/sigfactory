# frozen_string_literal: true

# Check the dispatch and reusable workflow boundary without starting a run.
require "minitest/autorun"
require "yaml"

class ResultSwitchesTest < Minitest::Test
  SWITCHES = %w[forward_results self_results isolated_results rescue_exits].freeze

  def setup
    dir = File.expand_path("../../.github/workflows", __dir__)
    @caller = YAML.safe_load_file("#{dir}/targets.yml")
    @target = YAML.safe_load_file("#{dir}/target.yml")
  end

  def inputs(workflow, trigger)
    (workflow["on"] || workflow.fetch(true)).fetch(trigger).fetch("inputs")
  end

  def test_both_paths_forward_independent_boolean_inputs
    steps = @target.fetch("jobs").fetch("measure").fetch("steps")
    step = steps.fetch(steps.index { _1["run"]&.include?("timed own_results ") })
    env = step.fetch("env")
    SWITCHES.each do |name|
      [inputs(@caller, "workflow_dispatch"), inputs(@target, "workflow_call")].each do |options|
        assert_equal "boolean", options.fetch(name).fetch("type")
        assert_equal false, options.fetch(name).fetch("default")
      end
      %w[measure fresh].each do |job|
        path = @caller.fetch("jobs").fetch(job)
        assert_equal "./.github/workflows/target.yml", path.fetch("uses")
        assert_equal "${{ inputs.#{name} || false }}", path.fetch("with").fetch(name)
      end
      flag = name == "rescue_exits" ? "" : " && '1' || '0'"
      assert_equal "${{ inputs.#{name}#{flag} }}", env.fetch("SIGFACTORY_#{name.upcase}")
    end
  end

  def test_permissions_are_unchanged
    read = { "contents" => "read" }
    write = { "contents" => "write" }
    assert_equal read, @caller.fetch("permissions")
    assert_equal read, @target.fetch("permissions")
    assert_equal({ "measure" => write, "fresh" => write },
                 @caller.fetch("jobs").transform_values { _1["permissions"] }.compact)
    assert_equal({ "measure" => read, "numbers" => read, "publish" => write },
                 @target.fetch("jobs").transform_values { _1["permissions"] }.compact)
  end
end

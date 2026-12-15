# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "open3"

class DependencyPrismNodesTest < Minitest::Test
  def test_the_installed_schema_matches_the_readers
    script = File.join(__dir__, "dependency_prism_nodes_conformance.rb")
    output, error, status = Open3.capture3(RbConfig.ruby, script)
    assert status.success?, error
    assert_operator JSON.parse(output).fetch("checks"), :>, 0
  end
end

# frozen_string_literal: true

# Hold the module names and inference rules to the locked library's
# answers. A spec group has no declaration of its own in the pipeline.
require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "spec_groups"

class SpecGroupsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/rspec/rails/configuration.rb" => { gem: "rspec-rails-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::SpecGroups::SEEN.transform_keys(&:to_sym)

  def test_the_contract_keeps_the_input
    text, = written("spec_groups", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
  end

  def test_a_folder_that_overrides_the_explicit_type_stops_the_contract
    assert_raises(RuntimeError) { written("spec_groups", text: BEFORE, sources: SOURCES, seen: SEEN.merge(explicit: "request")) }
  end
end

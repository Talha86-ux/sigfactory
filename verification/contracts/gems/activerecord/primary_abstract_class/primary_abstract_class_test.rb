# frozen_string_literal: true

# What the contract writes after the model queries: the member at the
# header of the class they declared, before the members of the models;
# and nothing when no conformance ran.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "primary_abstract_class"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class PrimaryAbstractClassTest < Minitest::Test
  include Contracts::ContractCase

  TEXT = "module ::ActiveRecord\nend\nclass ::ActiveRecord::Base\n  def self.establish: () -> void\nend\nclass ::Parcel < ::ActiveRecord::Base\nend\n"
  FACTS = { same_class: true, abstract: true, registered: true, repeat: true, conflict_preserved: true }.freeze

  def test_the_member_goes_at_the_header_of_the_base_class
    text, report = written("primary_abstract_class", text: TEXT, sources: {}, seen: FACTS)
    assert_equal TEXT.sub("class ::ActiveRecord::Base\n", "class ::ActiveRecord::Base\n  def self.primary_abstract_class: () -> self\n"), text
    assert report[:written]
    # The checker takes the receiver's type, and refuses another type and
    # an argument.
    assert_equal 2, Contracts::PrimaryAbstractClass.probe(text, report)
  end

  def test_a_fact_that_is_not_so_is_an_error_of_the_run
    error = assert_raises(RuntimeError) { written("primary_abstract_class", text: TEXT, sources: {}, seen: FACTS.merge(repeat: false)) }
    assert_match(/another value of repeat/, error.message)
  end

  def test_nothing_is_written_when_no_conformance_ran
    text, report = written("primary_abstract_class", text: TEXT)
    assert_equal TEXT, text
    refute report[:written]
  end
end

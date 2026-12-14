# frozen_string_literal: true

# What the core extension contract writes on a made-up run, and that it
# writes nothing when no conformance ran or when its conformance found
# other files loaded than the ones it stands on.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "core_ext"

class CoreExtTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("core_ext", text: BEFORE)
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/active_support/core_ext/object/blank.rb of activesupport-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }], written("core_ext", text: BEFORE, observations: { unresolved: reason })
  end

  def test_a_relation_interface_gets_blank_and_present
    signature = "interface ::Parcel::_Query\n  def where: () -> ::Parcel::_Query\nend\n"
    assert_equal "interface ::Parcel::_Query\n  def blank?: () -> bool\n  def present?: () -> bool\n  def where: () -> ::Parcel::_Query\nend\n",
      Contracts::CoreExt.relations(signature)
  end

  def test_an_interface_that_has_blank_stays_as_it_is
    signature = "interface ::Parcel::_Query\n  def blank?: () -> bool\nend\n"
    assert_equal signature, Contracts::CoreExt.relations(signature)
  end

  def test_a_method_the_signatures_declare_is_not_declared_again
    methods = { ["::Object", :instance, "present?"] => true }
    assert_equal "", Contracts::CoreExt.reopen(methods, "::Object", ["def present?: () -> bool"])
    assert_equal "class ::Object\n  def blank?: () -> bool\nend\n", Contracts::CoreExt.reopen(methods, "::Object", ["def blank?: () -> bool"])
  end
end

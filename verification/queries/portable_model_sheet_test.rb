# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_model_sheet"

class PortableModelSheetTest < Minitest::Test
  BODY = <<~RUBY_TEXT
    class Parcel < ApplicationRecord
      belongs_to :shelf
      def self.where(*) = super
      def label? = true
      def weigh = 1
    end
  RUBY_TEXT

  def sheet
    PortableModelSheet.new("Parcel", { columns: [] }, Prism.parse(BODY).value.statements.body.first)
  end

  def test_the_members_of_a_declaration_stand_in_its_order_and_not_in_the_order_they_came
    page = sheet
    page.member(:create, "  def create!: () -> ::Parcel\n", on: %i[collection])
    page.member(:pluck, "  def pluck: (:id) -> ::Array[::Integer]\n", on: %i[model collection relation])
    page.member(:where, "  def where: () -> ::Parcel::_Query\n", on: %i[model collection relation left])
    page.member(:types, "  type create_attributes = { }\n", on: %i[model])
    assert_equal "  type create_attributes = { }\n  def pluck: (:id) -> ::Array[::Integer]\n  def where: () -> ::Parcel::_Query\n", page.members(:model)
    assert_equal "  def where: () -> ::Parcel::_Query\n  def create!: () -> ::Parcel\n  def pluck: (:id) -> ::Array[::Integer]\n", page.members(:collection)
    assert_equal "  def where: () -> ::Parcel::_Query\n  def pluck: (:id) -> ::Array[::Integer]\n", page.members(:relation)
    assert_equal "  def where: () -> ::Parcel::_Query\n", page.members(:left)
    assert_equal "", page.members(:chain)
  end

  def test_a_family_adds_to_a_declaration_more_than_once_in_that_order
    page = sheet
    page.member(:writers, "  def label=: (::String) -> ::String\n", on: %i[model])
    page.member(:writers, "  def code=: (::String) -> ::String\n", on: %i[model])
    assert_equal "  def label=: (::String) -> ::String\n  def code=: (::String) -> ::String\n", page.members(:model)
  end

  def test_it_refuses_a_family_that_has_no_place_in_a_declaration
    error = assert_raises(ArgumentError) { sheet.member(:create, "  def create!: () -> void\n", on: %i[relation]) }
    assert_equal "create has no place in the relation of a model", error.message
    assert_raises(KeyError) { sheet.member(:where, "", on: %i[rows]) }
  end

  def test_a_family_sees_the_members_up_to_its_own_and_none_after
    page = sheet
    page.member(:index, "  def stamp=: (::Time) -> ::Time\n", on: %i[model])
    page.member(:dirty, "  def label_changed?: () -> bool\n", on: %i[model])
    assert page.declares?("  def stamp=:", upto: :predicates)
    refute page.declares?("  def label_changed?:", upto: :predicates)
    assert page.declares?("  def label_changed?:", upto: :dirty)
    refute page.declares?("  def label_changed?:", upto: :index)
  end

  def test_it_reads_the_class_body_for_what_the_model_defines_itself
    page = sheet
    assert_equal [:where], page.overridden
    assert_equal %w[label? weigh], page.instance_defs
    assert_equal [:belongs_to], page.calls.map(&:name)
    assert_equal "::Parcel", page.target
  end
end

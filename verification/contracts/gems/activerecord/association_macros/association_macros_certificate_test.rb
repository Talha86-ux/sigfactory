# frozen_string_literal: true

# Holds the certificate of the association macro contract to what it is
# for: Lean accepts the overloads the contract writes, and refuses a typed
# declaration left out or changed, an untyped call that hides a typed
# one, and an overload the rule does not write, also for a class with
# many declarations. Each case runs `certify` and Lean on a made-up output
# folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "association_macros"

class AssociationMacrosCertificateTest < Minitest::Test
  include Contracts::ContractCase

  TYPED = "(:parcels, ^() [self: ::Parcel::_Query] -> ::Parcel::_Query, dependent: :destroy) { () [self: singleton(::ShelfListing)] -> void } -> void"
  LOOSE = "(:notes, *untyped, **untyped) ?{ (*untyped) -> untyped } -> void"
  SCOPED = "(:stamps, ^() [self: ::Stamp::_Query] -> untyped, **untyped) ?{ (*untyped) -> untyped } -> void"
  DECLARED = { name: "parcels", target: "Parcel", options: "dependent: :destroy", block_extension: "ShelfListing", scoped: true }.freeze

  def text(*overloads) = "class ::Shelf\n  def self.has_many: #{overloads.join("\n    | ")}\nend\n"

  def certify(signatures, declared = [DECLARED])
    certified("association_macros", report: { models: [{ name: "Shelf", kinds: [{ kind: "has_many", declared: }] }] }, signatures:)
  end

  def test_the_written_overloads_are_accepted
    assert_equal [true, ""], certify(text(TYPED, SCOPED, LOOSE))
  end

  def test_a_typed_declaration_left_out_or_changed_is_refused
    refute certify(text(SCOPED, LOOSE)).first
    refute certify(text(TYPED.sub("dependent: :destroy", "dependent: :nullify"), LOOSE)).first
    refute certify(text(TYPED.sub(" -> ::Parcel::_Query,", " -> untyped,"), LOOSE)).first
    refute certify(text(TYPED.sub("ShelfListing", "OtherListing"), LOOSE)).first
  end

  def test_an_untyped_call_that_hides_a_typed_one_is_refused
    refute certify(text(TYPED, LOOSE.sub(":notes", ":parcels"))).first
    refute certify(text(TYPED, "(:other) -> ::String")).first
  end

  # A class with many declarations of one kind: one theorem holds them all.
  def test_many_declarations_are_accepted
    names = (1..60).map { "items_#{_1}" }
    declared = names.map { { name: _1, target: "Parcel", options: "dependent: :destroy", scoped: false } }
    overloads = names.map { "(:#{_1}, dependent: :destroy) -> void" }
    assert_equal [true, ""], certify(text(*overloads), declared)
  end
end

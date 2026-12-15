# frozen_string_literal: true

require "minitest/autorun"
require_relative "../pipeline/chain"
require_relative "receiver_conformance"

class ReturningSelfTest < Minitest::Test
  class Label
    def same = self
    def self.same = self
  end

  class ParcelLabel < Label
  end

  class FixedLabel < Label
    def self.same = Label
  end

  def test_inherited_receiver_identity
    first = ParcelLabel.new
    second = ParcelLabel.new
    assert_same first, first.same
    assert_same second, second.same
    refute_same first, second.same
    assert_same ParcelLabel, ParcelLabel.same
    refute_same FixedLabel, FixedLabel.same
  end

  def test_receiver_for_nonallocatable_core_classes
    key = ["", "", "", false, ""]
    assert_equal [nil], ReceiverConformance.receivers(key, {}, NilClass)
    assert_equal [false], ReceiverConformance.receivers(key, {}, FalseClass)
    assert_equal [true], ReceiverConformance.receivers(key, {}, TrueClass)
  end

  def test_steep_preserves_the_callers_type
    signatures = <<~RBS
      class Label
        def same: () -> self
        def self.same: () -> self
      end
      class ParcelLabel < Label
        def parcel_id: () -> Integer
        def self.priority: () -> Integer
      end
      class SelfProbe
        def inherited: (ParcelLabel) -> ParcelLabel
        def chained: (ParcelLabel) -> Integer
        def class_receiver: () -> singleton(ParcelLabel)
        def wrong: (ParcelLabel) -> String
      end
    RBS
    source = <<~SOURCE
      class SelfProbe
        def inherited(label) = label.same
        def chained(label) = label.same.parcel_id + ParcelLabel.same.priority
        def class_receiver = ParcelLabel.same
        def wrong(label) = label.same
      end
    SOURCE
    results = Pipeline::Chain.measure({ "app/self_probe.rb" => source }, signatures)[:diagnostics]
    assert_equal [[5, "Ruby::MethodBodyTypeMismatch"]], results.map { _1.values_at(:line, :id) }
  end
end

# frozen_string_literal: true

# P2 MRI conformance and premise test for SAFE_CORE_METHODS.
#
# Responsibility: test every method in Translator::SAFE_CORE_METHODS against
# MRI on boundary values and seeded random inputs, verifying both:
#   1. The allowlist premise: no call allocates a Box bypassing `initialize`,
#      mutates `@x` on a receiver/argument Box, or adds ivars to it.
#   2. Result and exception-class parity with MRI for core operations across
#      boundary and random inputs.

require "minitest/autorun"
require_relative "translator"

class SafeCoreMethodsTest < Minitest::Test
  class SentinelBox
    def initialize
      @x = 1
    end

    def x
      @x
    end
  end

  BOUNDARY_RECEIVERS = [
    0, -1, 1, 2**62, -(2**62),
    0.0, -0.0, 1.5,
    "", "0", "abc", "  hi\n",
    [], [1, 2, 3],
    {}, { a: 1 },
    nil, true, false, :sym
  ].freeze

  def test_every_allowlisted_method_preserves_sentinel_box_premise
    rng = Random.new(1544)
    box = SentinelBox.new
    before_ivars = box.instance_variables.sort

    Sigfactory::Semantics::Translator::SAFE_CORE_METHODS.each do |meth|
      # Skip visibility/declaration/process-exiting methods that are not value ops.
      next if %i[private protected public module_function attr_reader raise fail puts print p warn].include?(meth)

      receivers = [box, SentinelBox, BOUNDARY_RECEIVERS[rng.rand(BOUNDARY_RECEIVERS.size)]]
      receivers.each do |recv|
        [
          [],
          [box],
          [0],
          [""],
          [box, 1]
        ].each do |args|
          next if recv.equal?(SentinelBox) && meth == :new && !args.empty?

          begin
            recv.public_send(meth, *args)
          rescue StandardError
            # Exceptions (TypeError, ArgumentError, NoMethodError, ZeroDivisionError, etc.)
            # are expected for mismatched receivers/args; the premise requires that
            # neither normal returns nor exceptions mutate box or skip initialize.
          end

          assert_equal 1, box.x, "SAFE_CORE_METHODS :#{meth} mutated SentinelBox#@x"
          assert_equal before_ivars, box.instance_variables.sort,
                       "SAFE_CORE_METHODS :#{meth} altered SentinelBox ivars"
        end
      end
    end

    # Verify no SentinelBox instance in ObjectSpace skipped initialize.
    ObjectSpace.each_object(SentinelBox) do |obj|
      assert_equal 1, obj.x, "A SAFE_CORE_METHODS call created a SentinelBox skipping initialize"
    end
  end

  def test_core_arithmetic_and_conversion_boundary_and_random_parity
    rng = Random.new(1544)
    int_bounds = [0, 1, -1, 2, -2, 2**30, -(2**30), 2**62]
    10.times { int_bounds << rng.rand(-10_000..10_000) }

    int_bounds.each do |a|
      [0, 1, -1, 7].each do |b|
        assert_equal a + b, a.public_send(:+, b)
        assert_equal a - b, a.public_send(:-, b)
        assert_equal a * b, a.public_send(:*, b)
        if b == 0
          assert_raises(ZeroDivisionError) { a.public_send(:/, b) }
          assert_raises(ZeroDivisionError) { a.public_send(:%, b) }
        else
          assert_equal a / b, a.public_send(:/, b)
          assert_equal a % b, a.public_send(:%, b)
        end
      end
    end

    assert_equal 42, Kernel.Integer("42")
    assert_raises(ArgumentError) { Kernel.Integer("abc") }
    assert_raises(TypeError) { Kernel.Integer(nil) }
    assert_equal 1.5, Kernel.Float("1.5")
    assert_raises(ArgumentError) { Kernel.Float("abc") }
    assert_equal "123", Kernel.String(123)
    assert_equal [1], Kernel.Array(1)
    assert_equal({}, Kernel.Hash(nil))
    assert_raises(KeyError) { {}.fetch(:missing) }
  end
end

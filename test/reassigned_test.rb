# frozen_string_literal: true

require "test_helper"
require "sigfactory/reassigned"

# Which defs read a local that is written again where the checker does not
# follow the write: in a block, a lambda, a loop, a rescue, an ensure, or a
# begin that a retry runs again.
class ReassignedTest < Minitest::Test
  def defs(text) = Sigfactory::Reassigned.defs(text)

  def test_a_local_written_again_in_a_block_counts
    assert_equal [1], defs(<<~RUBY)
      def last(items)
        found = nil
        items.each { |item| found = item }
        found
      end
    RUBY
  end

  def test_a_value_built_from_such_a_local_counts_too
    assert_equal [1], defs(<<~RUBY)
      def counted(items)
        count = 0
        items.each { count += 1 }
        [count]
      end
    RUBY
  end

  def test_a_loop_a_lambda_a_rescue_an_ensure_and_a_retry_count
    assert_equal [1, 6, 11, 20, 25], defs(<<~RUBY)
      def looped
        line = nil
        while (line = gets); end
        line
      end
      def called
        value = nil
        set = -> { value = 1 }
        value
      end
      def rescued
        value = 1
        begin
          risky
        rescue
          value = "failed"
        end
        value
      end
      def ensured
        value = 1
        begin; risky; ensure; value = 2; end
        value
      end
      def retried
        tries = 0
        begin
          tries = tries + 1
          risky
        rescue
          retry
        end
        tries
      end
    RUBY
  end

  def test_a_branch_a_block_local_a_block_parameter_and_an_unread_local_do_not_count
    assert_empty defs(<<~RUBY)
      def branched(flag)
        value = nil
        value = 1 if flag
        value
      end
      def local(items)
        items.each { |item| seen = item; seen }
      end
      def shadowed(items)
        value = nil
        items.each { |value| value = 1 }
        value
      end
      def unread(items)
        value = nil
        items.each { |item| value = item }
        nil
      end
    RUBY
  end

  def test_a_def_inside_a_def_or_a_class_is_its_own
    assert_equal [3], defs(<<~RUBY)
      def outer(items)
        value = nil
        def inner(items)
          value = nil
          items.each { |item| value = item }
          value
        end
        value
      end
    RUBY
  end
end

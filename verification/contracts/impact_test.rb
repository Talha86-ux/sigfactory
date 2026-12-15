# frozen_string_literal: true

# The counts of what one contract changes: calls typed and lost, errors
# gone and appeared, told apart by place, code and message, and the lines
# of signatures a contract adds, counted as a multiset.

require "minitest/autorun"
require_relative "impact"

class ImpactTest < Minitest::Test
  def row(line, id, severity = "error", message = "m") = { path: "app/a.rb", line:, column: 1, id:, severity:, message: }

  def test_the_calls_typed_and_the_errors_gone_and_appeared
    before = { diagnostics: [row(1, "Sigfactory::UntypedCall", "warning"), row(2, "Sigfactory::UntypedCall", "warning"), row(3, "Ruby::NoMethod")] }
    after = { diagnostics: [row(2, "Sigfactory::UntypedCall", "warning"), row(4, "Ruby::ArgumentTypeMismatch"), row(4, "Ruby::ArgumentTypeMismatch")] }
    counts = Contracts::Impact.compare(before, after)
    assert_equal({ before: 2, after: 1, typed: 1, lost: 0 }, counts.fetch(:untyped))
    assert_equal({ before: 1, after: 1, gone: 1, appeared: 1, gone_at: ["app/a.rb:3 Ruby::NoMethod"],
                   appeared_at: ["app/a.rb:4 Ruby::ArgumentTypeMismatch"] }, counts.fetch(:errors))
  end

  def test_the_same_error_with_another_message_is_another_error
    counts = Contracts::Impact.compare({ diagnostics: [row(1, "Ruby::NoMethod", "error", "a")] }, { diagnostics: [row(1, "Ruby::NoMethod", "error", "b")] })
    assert_equal [1, 1], counts.fetch(:errors).values_at(:gone, :appeared)
  end

  def test_a_line_written_again_counts
    assert_equal 2, Contracts::Impact.added_lines("class A\nend\n", "class A\nend\nclass A\nend\n")
    assert_equal 0, Contracts::Impact.added_lines("a\nb\n", "b\na\n")
  end
end

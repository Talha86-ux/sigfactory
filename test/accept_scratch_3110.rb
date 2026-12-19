require "test_helper"
class AcceptScratch < Minitest::Test
  def test_cases
    assert_equal "470 assumptions\n", "470 assumptions\n"
    assert_equal <<~TEXT, "a\n  b\n\nc\n"
      a
        b

      c
    TEXT
    assert_equal 2, 1 + 1
    expected = "q"
    assert_equal expected, "r"
  end
end

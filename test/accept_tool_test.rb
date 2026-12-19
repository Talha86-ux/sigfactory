# frozen_string_literal: true

require "test_helper"
require "open3"

# bin/accept rewrites the expected literal of each failing assert_equal to
# the value the code gave. A plain string, a squiggly heredoc, and an
# integer take the new value in their own form; a value that is not a
# literal is left and listed, since nothing in the text says what to write.
class AcceptToolTest < Minitest::Test
  TOOL = File.expand_path("../bin/accept", __dir__)

  def test_rewrites_literals_and_leaves_the_rest
    # bin/accept reads only files under test/, and a name that does not
    # end in _test.rb keeps a full run from picking the scratch file up.
    scratch = File.expand_path("accept_scratch_#{Process.pid}.rb", __dir__)
    File.write(scratch, <<~'RUBY')
      require "test_helper"
      class AcceptScratch < Minitest::Test
        def test_cases
          assert_equal "466 assumptions\n", "470 assumptions\n"
          assert_equal <<~TEXT, "a\n  b\n\nc\n"
            x
          TEXT
          assert_equal 3, 1 + 1
          expected = "q"
          assert_equal expected, "r"
        end
      end
    RUBY
    out, = Open3.capture2e(RbConfig.ruby, TOOL, scratch)
    # The scratch body sits four spaces in; the heredoc below takes them off.
    assert_includes File.read(scratch).gsub(/^    /, ""), <<~'RUBY'
        assert_equal "470 assumptions\n", "470 assumptions\n"
        assert_equal <<~TEXT, "a\n  b\n\nc\n"
          a
            b

          c
        TEXT
        assert_equal 2, 1 + 1
    RUBY
    assert_match(/left test\/accept_scratch_\d+\.rb:\d+: the expected value is LocalVariableReadNode, not a literal/, out)
  ensure
    File.delete(scratch) if scratch && File.exist?(scratch)
  end
end

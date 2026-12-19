# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"

# bin/stages resumes a long measurement at the first stage with no mark. A
# finished stage must not run again, a failed one must, and the variables
# set before the first stage must hold in each.
class StagesToolTest < Minitest::Test
  TOOL = File.expand_path("../bin/stages", __dir__)

  def test_a_second_run_starts_at_the_failed_stage
    Dir.mktmpdir do |dir|
      script = File.join(dir, "run.sh")
      File.write(script, <<~SH)
        O=#{dir}/out; mkdir -p $O
        ## stage first
        echo x >> $O/first
        ## stage second
        echo y >> $O/second; test -f #{dir}/fixed
      SH
      state = File.join(dir, "state")
      out, status = Open3.capture2e(RbConfig.ruby, TOOL, "run", script, "--state", state)
      assert_equal 1, status.exitstatus, out
      File.write(File.join(dir, "fixed"), "")
      out, status = Open3.capture2e(RbConfig.ruby, TOOL, "run", script, "--state", state)
      assert status.success?, out
      assert_equal "x\n", File.read(File.join(dir, "out/first"))
      assert_equal "y\ny\n", File.read(File.join(dir, "out/second"))
      out, = Open3.capture2e(RbConfig.ruby, TOOL, "status", script, "--state", state)
      assert_match(/^second +done in \d+ s/, out)
    end
  end
end

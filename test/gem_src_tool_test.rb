# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"

# bin/gem-src fills a cache once. A gem whose folder holds its gemspec is
# taken as done, so a second run fetches nothing; these tests stay off the
# network by laying that folder down first.
class GemSrcToolTest < Minitest::Test
  TOOL = File.expand_path("../bin/gem-src", __dir__)

  def test_a_cached_gem_of_the_lock_is_not_fetched_again
    Dir.mktmpdir do |dir|
      cache = File.join(dir, "cache")
      FileUtils.mkdir_p(File.join(cache, "rack-3.1.8"))
      File.write(File.join(cache, "rack-3.1.8/rack.gemspec"), "")
      lock = File.join(dir, "Gemfile.lock")
      File.write(lock, <<~LOCK)
        GEM
          remote: https://rubygems.org/
          specs:
            rack (3.1.8)

        PLATFORMS
          ruby

        DEPENDENCIES
          rack
      LOCK
      out, status = Open3.capture2e(RbConfig.ruby, TOOL, lock, "--into", cache)
      assert status.success?, out
      assert_equal "#{cache}/rack-3.1.8\n", out
    end
  end

  def test_a_name_without_a_version_is_refused
    out, status = Open3.capture2e(RbConfig.ruby, TOOL, "rack", "--into", Dir.tmpdir)
    refute status.success?
    assert_match(/rack is not NAME-VERSION/, out)
  end
end

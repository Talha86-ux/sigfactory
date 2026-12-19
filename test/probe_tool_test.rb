# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"

# bin/probe is the research tool that runs soundness probes: it must call a
# type that misses the run-time value a hole, and an untyped or holding one
# not, or every gate that reads it is wrong. Steep only, so the test does
# not depend on scarp's platforms.
class ProbeToolTest < Minitest::Test
  PROBE = File.expand_path("../bin/probe", __dir__)

  def probe(source, expression)
    Open3.capture2e(RbConfig.ruby, PROBE, "--checker", "steep", "-j", "2", "-e", source, "-x", expression)
  end

  def test_a_type_that_misses_the_value_is_a_hole
    # The write comes from outside the text, which body inference takes as
    # a closed world, so the type stays a hole a probe must report.
    out, status = probe(%(class Q\n  def initialize = @h = { "a" => 1 }\n  def get = @h["b"]\nend\n), %(q = Q.new; q.instance_variable_get(:@h)["b"] = "s"; q.get))
    refute status.success?, out
    assert_match(/^HOLE    steep inline: ::Integer \| nil  \(run time: "s"\)$/, out)
  end

  def test_a_type_that_holds_the_value_is_ok
    out, status = probe(%(class Q\n  def get = [1, nil].sample\nend\n), "Q.new.get")
    assert status.success?, out
    assert_match(/^ok      steep inline: ::Integer \| nil/, out)
  end

  # A folder of the gate holds files of other forms; they are named and
  # skipped, and a case whose target the signatures lack says so.
  def test_a_file_of_another_form_is_skipped_by_name
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "notes_cases.rb"), "HELPERS = 1\n")
      File.write(File.join(dir, "hash_cases.rb"), %(CASES = { "a" => "class C; end" }\n))
      File.write(File.join(dir, "cases.rb"), %(CASES = [["k", "class Q\n  def get = 1\nend\n", "Q.new.get"], ["t", "class C\n  def x = 1\nend\n", "C.new.x"]]\n))
      out, = Open3.capture2e(RbConfig.ruby, PROBE, "--checker", "steep", dir)
      assert_match(%r{skipped .*notes_cases\.rb: sets no CASES}, out)
      assert_match(%r{skipped .*hash_cases\.rb: CASES is not a list}, out)
      assert_match(/^ok      steep .*k: ::Integer/, out)
      assert_match(/^error   steep .*t: .*no class ::Q in the signatures/, out)
    end
  end

  # Against a base, only a verdict that moved is printed, and a second run
  # on the same commit reads its rows from the cache.
  def test_a_base_prints_only_changed_verdicts
    Dir.mktmpdir do |cache|
      env = { "SIGFACTORY_PROBE_CACHE" => cache }
      args = [RbConfig.ruby, PROBE, "--checker", "steep", "--base", "HEAD", "-e", "class Q\n  def get = 1\nend\n", "-x", "Q.new.get"]
      out, status = Open3.capture2e(env, *args)
      assert status.success?, out
      assert_match(/^1 rows, 0 changed: 0 new HOLE or error, 0 gone; base has 0 HOLE or error$/, out)
      refute_empty Dir[File.join(cache, "*.json")]
    end
  end
end

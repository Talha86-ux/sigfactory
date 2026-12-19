# frozen_string_literal: true

require "test_helper"
require "open3"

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
    out, status = probe(%(class Q\n  def initialize = @h = { "a" => 1 }\n  def table = @h\n  def get = @h["b"]\nend\n), %(q = Q.new; q.table["b"] = "s"; q.get))
    refute status.success?, out
    assert_match(/^HOLE    steep inline: ::Integer \| nil  \(run time: "s"\)$/, out)
  end

  def test_a_type_that_holds_the_value_is_ok
    out, status = probe(%(class Q\n  def get = [1, nil].sample\nend\n), "Q.new.get")
    assert status.success?, out
    assert_match(/^ok      steep inline: ::Integer \| nil/, out)
  end
end

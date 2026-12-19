# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"
require "fileutils"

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

  # A singleton target reads the class's own method, and a source under
  # sig/ is the project's own signature file, not Ruby to load.
  def test_a_singleton_target_and_a_signature_file
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "cases.rb"), <<~'RUBY')
        CASES = [
          ["s", "class C\n  def self.x = 1\nend\n", "C.x", "C.x"],
          ["g", { "probe.rb" => "class C\n  def y = @y\nend\n", "sig/c.rbs" => "class C\n  def y: () -> Integer\nend\n" }, "C.new.y", "C#y"]
        ]
      RUBY
      out, = Open3.capture2e(RbConfig.ruby, PROBE, "--checker", "steep", dir)
      assert_match(/^ok      steep .*s: ::Integer  \(run time: 1\)$/, out)
      assert_match(/^HOLE    steep .*g: ::Integer  \(run time: nil\)$/, out)
    end
  end

  # A folder's .probeignore drops the files a converted copy stands in for,
  # and a case file's own locals do not reach the reader's.
  def test_a_probeignore_drops_listed_files
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "old"))
      File.write(File.join(dir, "old/cases.rb"), %(CASES = [["x", "class Q\\n  def get = 1\\nend\\n", "Q.new.get"]]\n))
      File.write(File.join(dir, "new_cases.rb"), %(file = 1\nholder = 2\nCASES = [["y", "class Q\\n  def get = 1\\nend\\n", "Q.new.get"]]\n))
      File.write(File.join(dir, ".probeignore"), "# converted\nold/*.rb\n")
      out, status = Open3.capture2e(RbConfig.ruby, PROBE, "--checker", "steep", dir)
      assert status.success?, out
      assert_match(/skipped 1 files listed in .*\.probeignore/, out)
      assert_match(/^ok      steep .*y: ::Integer/, out)
      refute_match(/ x: /, out)
    end
  end

  # --all reads the folder the environment names, runs its prepare script
  # first, and compares with a base.
  def test_all_reads_the_gate_folder
    Dir.mktmpdir do |dir|
      Dir.mktmpdir do |cache|
        File.write(File.join(dir, "source.txt"), %(CASES = [["p", "class Q\\n  def get = 1\\nend\\n", "Q.new.get"]]\n))
        File.write(File.join(dir, ".probe-prepare.rb"), %(File.write(File.join(__dir__, "made_cases.rb"), File.read(File.join(__dir__, "source.txt")))\n))
        env = { "SIGFACTORY_PROBE_GATE" => dir, "SIGFACTORY_PROBE_CACHE" => cache }
        out, status = Open3.capture2e(env, RbConfig.ruby, PROBE, "--checker", "steep", "--all", "--base", "HEAD")
        assert status.success?, out
        assert File.exist?(File.join(dir, "made_cases.rb")), out
        assert_match(/^1 rows, 0 changed/, out)
      end
    end
  end

  # Shards deal the cases round robin, so N machines run every case once.
  def test_shards_deal_the_cases_round_robin
    Dir.mktmpdir do |dir|
      rows = (0..2).map { %([#{"c#{it}".inspect}, "class Q\n  def get = #{it}\nend\n", "Q.new.get"]) }
      File.write(File.join(dir, "cases.rb"), "CASES = [#{rows.join(", ")}]\n")
      outs = %w[0/2 1/2].map { Open3.capture2e(RbConfig.ruby, PROBE, "--checker", "steep", "--shard", it, dir).first }
      assert_equal [%w[c0 c2], %w[c1]], outs.map { it.scan(/^ok +steep (c\d):/).flatten.sort }, outs.join
    end
  end
# A case of the shop reads the type the rounds decided in a booted copy,
# and checks the value the case recorded against it.
def test_a_shop_case_reads_the_rounds_of_a_copy
  Shop.require!(self)
  Dir.mktmpdir do |dir|
    shop = %(SHOP = { "write" => { "app/models/probe_box.rb" => "class ProbeBox\n  def get = 1\nend\n" } }.freeze\n)
    File.write(File.join(dir, "shop_cases.rb"), shop + %(CASES = [["held", nil, "1", "ProbeBox#get"], ["missed", nil, "'s'", "ProbeBox#get"], ["none", nil, "1", "ProbeBox#nothing"], ["ancestor", nil, "Instance[%w[Integer Comparable Object]]", "ProbeBox#get"], ["stranger", nil, "Instance[%w[ProbeBox Object]]", "ProbeBox#get"]].freeze\n))
    out, = Open3.capture2e(RbConfig.ruby, PROBE, "--checker", "steep", dir)
    assert_match(/^ok      steep held: ::Integer/, out)
    # An app's value is written as its ancestors, read by name.
    assert_match(/^ok      steep ancestor: ::Integer  \(run time: #<Integer>\)/, out)
    assert_match(/^HOLE    steep stranger: ::Integer  \(run time: #<ProbeBox>\)/, out)
    assert_match(/^HOLE    steep missed: ::Integer  \(run time: "s"\)/, out)
    assert_match(/^error   steep none: .*no row ProbeBox#nothing/, out)
  end
end
end

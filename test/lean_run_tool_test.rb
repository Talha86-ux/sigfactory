# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"

# bin/lean-run compiles the files a Lean file imports into a cache keyed by
# their texts. A changed import must be compiled again, or a run reads an
# olean of the old text.
class LeanRunToolTest < Minitest::Test
  TOOL = File.expand_path("../bin/lean-run", __dir__)

  def setup
    skip "lean is not on the PATH" unless system("lean --version", out: File::NULL, err: File::NULL)
  end

  def test_a_changed_import_is_compiled_again
    Dir.mktmpdir do |dir|
      env = { "SIGFACTORY_LEAN_CACHE" => File.join(dir, "cache") }
      File.write(File.join(dir, "Base.lean"), "def answer : Nat := 1\n")
      main = File.join(dir, "Main.lean")
      File.write(main, "import Base\ndef main (args : List String) : IO Unit := IO.println s!\"{answer} {args}\"\n")
      out, status = Open3.capture2e(env, RbConfig.ruby, TOOL, main, "x")
      assert status.success?, out
      assert_equal "bin/lean-run: compiling #{dir}/Base.lean\n1 [x]\n", out
      out, = Open3.capture2e(env, RbConfig.ruby, TOOL, main, "x")
      assert_equal "1 [x]\n", out
      File.write(File.join(dir, "Base.lean"), "def answer : Nat := 2\n")
      out, = Open3.capture2e(env, RbConfig.ruby, TOOL, main, "x")
      assert_equal "bin/lean-run: compiling #{dir}/Base.lean\n2 [x]\n", out
    end
  end
end

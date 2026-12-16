# frozen_string_literal: true

# A kept conformance result stands on the files of the record, so the record
# must hold each file the process loaded, read, or listed, at any time
# before it ends, and nothing it never met. The watched process is a child
# Ruby, since watching changes File, IO, and Dir for the whole process.
require "minitest/autorun"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "repository_inputs"

class RepositoryInputsTest < Minitest::Test
  SCRIPT = <<~RUBY
    require #{File.expand_path("repository_inputs.rb", __dir__).inspect}
    root = ARGV.fetch(0)
    RepositoryInputs.watch(root, skip: [File.join(root, "out")])
    require File.join(root, "lib", "loaded")
    later = -> { require File.join(root, "lib", "later") }
    File.read(File.join(root, "data", "read.txt"))
    require "pathname"
    Pathname(File.join(root, "data", "listed")).children
    File.file?(File.join(root, "data", "absent.txt"))
    Dir.glob("*.rb", base: File.join(root, "lib"))
    File.write(File.join(root, "out", "written.txt"), "out")
    File.read(File.join(root, "out", "written.txt"))
    later.call
    require "json"
    print JSON.generate(RepositoryInputs.record)
  RUBY

  def setup
    @root = Dir.mktmpdir
    { "lib/loaded.rb" => "", "lib/later.rb" => "", "lib/unloaded.rb" => "", "data/read.txt" => "a",
      "data/listed/one.txt" => "", "data/other.txt" => "", "out/.keep" => "" }.each do |path, text|
      FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
      File.write(File.join(@root, path), text)
    end
    @script = File.join(Dir.mktmpdir, "watched.rb")
    File.write(@script, SCRIPT)
  end

  def teardown
    FileUtils.remove_entry(@root)
    FileUtils.remove_entry(File.dirname(@script))
  end

  def record
    out, err, status = Open3.capture3(RbConfig.ruby, @script, @root)
    assert status.success?, err
    JSON.parse(out)
  end

  def test_the_record_holds_what_the_process_met_and_nothing_else
    record = record()
    assert_equal ["data/absent.txt", "data/read.txt", "lib/later.rb", "lib/loaded.rb"], record.fetch("files").keys
    assert_nil record.dig("files", "data/absent.txt")
    assert_equal ["data/listed"], record.fetch("listed").keys
    assert_equal [["*.rb", "lib"]], record.fetch("globs").map { _1.values_at("pattern", "base") }
    assert_empty RepositoryInputs.differences(record, @root)
  end

  def test_a_change_to_what_it_met_is_a_difference_and_to_anything_else_is_not
    record = record()
    File.write(File.join(@root, "lib", "unloaded.rb"), "# changed")
    File.write(File.join(@root, "data", "other.txt"), "changed")
    File.write(File.join(@root, "out", "written.txt"), "changed")
    assert_empty RepositoryInputs.differences(record, @root)
    File.write(File.join(@root, "lib", "later.rb"), "# changed")
    File.write(File.join(@root, "data", "absent.txt"), "")
    File.write(File.join(@root, "data", "listed", "two.txt"), "")
    File.write(File.join(@root, "lib", "new.rb"), "")
    assert_equal ["data/absent.txt", "lib/later.rb", "data/listed/", "glob *.rb"], RepositoryInputs.differences(record, @root)
  end

  def test_another_checkout_with_the_same_files_has_no_difference
    record = record()
    other = Dir.mktmpdir
    FileUtils.cp_r("#{@root}/.", other)
    assert_empty RepositoryInputs.differences(record, other)
  ensure
    FileUtils.remove_entry(other) if other
  end

  def test_a_path_two_processes_met_in_two_states_matches_no_state
    one = { "files" => { "a.rb" => "1" }, "listed" => {}, "globs" => [] }
    two = { "files" => { "a.rb" => "2", "b.rb" => nil }, "listed" => {}, "globs" => [] }
    merged = RepositoryInputs.merge([one, two])
    assert_equal({ "a.rb" => "changed while it ran", "b.rb" => nil }, merged.fetch("files"))
    assert_nil RepositoryInputs.merge([])
  end
end

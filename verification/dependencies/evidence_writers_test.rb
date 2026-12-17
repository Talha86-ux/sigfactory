# frozen_string_literal: true

# Exercise the writer boundary without installing or booting a target.
require "minitest/autorun"
require "tmpdir"
require_relative "loaded_gems"
require_relative "repository_inputs"
require_relative "run_evidence"

class EvidenceWritersTest < Minitest::Test
  def intercept(name, replacement)
    original = Dir.method(name)
    Dir.define_singleton_method(name) { |*args| replacement.call(*args) }
    yield
  ensure
    Dir.define_singleton_method(name, original)
  end

  def part(folder, name)
    previous = ENV[RunEvidence::PART]
    ENV[RunEvidence::PART] = name
    RunEvidence.write(folder, name, {})
    # Give each child a distinct closure to detect dropped or crossed parts.
    path = File.join(RunEvidence.parts_folder(folder, name), "#{Process.pid}.json")
    data = JSON.parse(File.read(path))
    data.fetch("methods")["paper lib/paper.rb Paper##{name}@0"] = Digest::SHA256.hexdigest(name)
    File.write(path, JSON.generate(data))
  ensure
    ENV[RunEvidence::PART] = previous
  end

  def finish(folder, name)
    RunEvidence.write(folder, name, {}, nil, true)
  end

  def snapshot(folder)
    Dir.children(folder).sort.to_h { |file| [file, File.binread(File.join(folder, file))] }
  end

  def test_last_writer_finishes_between_empty_check_and_removal
    Dir.mktmpdir do |folder|
      part(folder, "first")
      shared = File.join(folder, "parts")
      empty = Dir.method(:empty?)
      pending = true
      # Force the old check/remove interleaving without scheduling sleeps.
      check = lambda do |path|
        empty.call(path).tap do |yes|
          if yes && path == shared && pending
            pending = false
            finish(folder, "last")
          end
        end
      end
      intercept(:empty?, check) { finish(folder, "first") }
      finish(folder, "last") if pending
      assert_equal 6, snapshot(folder).size
    end
  end

  def test_parallel_evidence_matches_serial_including_an_unfinished_sibling
    names = %w[one two three]
    serial = Dir.mktmpdir do |folder|
      names.each do |name|
        part(folder, name)
        finish(folder, name)
      end
      snapshot(folder)
    end
    assert_equal 9, serial.size
    names.each do |name|
      assert_equal "paper lib/paper.rb Paper##{name}@0 #{Digest::SHA256.hexdigest(name)}\n", serial.fetch("#{name}.closure")
    end
    3.times do
      Dir.mktmpdir do |folder|
        part(folder, "three")
        pending = snapshot(RunEvidence.parts_folder(folder, "three"))
        ready, signal = IO.pipe
        start, go = IO.pipe
        writers = names.take(2).map do |name|
          fork do
            go.close
            part(folder, name)
            signal.close
            start.read
            finish(folder, name)
          end
        end
        signal.close
        start.close
        ready.read
        ready.close
        go.close
        statuses = writers.map { Process.wait2(_1).last }
        assert statuses.all?(&:success?), statuses.inspect
        assert_equal pending, snapshot(RunEvidence.parts_folder(folder, "three"))
        finish(folder, "three")
        assert_equal serial, snapshot(folder)
      end
    end
  end

  def test_missing_part_and_cleanup_errors_propagate
    Dir.mktmpdir do |folder|
      part(folder, "one")
      path = RunEvidence.parts_folder(folder, "one")
      File.symlink("missing", File.join(path, "lost.json"))
      assert_raises(Errno::ENOENT) { finish(folder, "one") }
      File.delete(File.join(path, "lost.json"))
      intercept(:rmdir, ->(*) { raise Errno::EACCES }) do
        assert_raises(Errno::EACCES) { finish(folder, "one") }
      end
      File.write(File.join(path, "other"), "keep")
      assert_raises(Errno::ENOTEMPTY) { finish(folder, "one") }
      assert_equal "keep", File.read(File.join(path, "other"))
    end
  end
end

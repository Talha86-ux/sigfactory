# frozen_string_literal: true

require "test_helper"
require "sigfactory/baseline"

# The shelf and text count faults. Tools can still visit every call.
class NilReadsTest < Minitest::Test
  def test_the_command_prints_one_line_but_keeps_both_places
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      path = "app/services/note_reader.rb"
      FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
      File.write(File.join(dir, path), <<~RUBY)
        class NoteReader
          def run
            note = ENV["NOTE"]
            note.strip
            note.size
          end
        end
      RUBY
      args = ["check", "--no-baseline", path]
      status, out, err = Shop.sigfactory(dir, *args)
      assert_equal 1, status, err
      assert_equal 1, out.lines.size, err + out
      assert_match(/1 later read at 5/, out)
      _, json, = Shop.sigfactory(dir, *args, "--format", "json")
      first, later = json.lines.map { JSON.parse(_1) }
      assert_equal first.fetch("finding_id"), later.fetch("folded_into")
    end
  end

  def test_a_block_parameter_and_another_kind_of_error_are_separate
    rows = Probe.check(<<~RUBY, rbs: "class Probe\n  def run: (String?, Array[String?]) -> untyped\nend")
      class Probe
        def run(note, notes)
          note.strip
          notes.each { |note| note.size }
          notes.fetch("bad")
          note.size
        end
      end
    RUBY
    assert_equal [3, 4, 5], Sigfactory::NilReads.new(rows).firsts.map(&:line)
  end

  def test_reads_of_one_binding_between_writes
    rows = Probe.check(<<~RUBY, rbs: <<~RBS)
      class Probe
        def run(a, b)
          a.size
          b.size
          @note.size
          a.strip
          a = b
          a.size
          @note.strip
          b.strip
        end

        def other(a)
          a.strip
          @note.size
        end
      end
    RUBY
      class Probe
        @note: String?
        def run: (String?, String?) -> untyped
        def other: (String?) -> untyped
      end
    RBS
    reads = Sigfactory::NilReads.new(rows)
    assert_equal [3, 4, 5, 8, 14, 15], reads.firsts.map(&:line)
    assert_equal 6, Sigfactory::Baseline.of(reads.firsts).size
    assert_match(/1 later read at 6/, reads.line(rows.first))
    json = reads.entries(reads.firsts)
    assert_equal rows.map(&:line), json.map { _1.fetch(:line) }
    assert_equal json.first.fetch(:finding_id), json[3].fetch(:folded_into)
    assert_empty reads.entries([])
  end
end

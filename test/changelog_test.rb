# frozen_string_literal: true

require "minitest/autorun"
require "hegel"
require "open3"
require "tmpdir"
require "fileutils"

load File.expand_path("../bin/changelog", __dir__)

# Each change writes its CHANGELOG entry in a file of its own, and a release
# gathers them, so that pull requests do not conflict on CHANGELOG.md.
class ChangelogTest < Minitest::Test
  include Hegel::Syntax::Methods

  OLD = "# Changelog\n\n## [Unreleased]\n\n- Held a.\n- Held b.\n\n## [0.3.0] - 2026-12-13\n\n- Old.\n"

  def entry(name, text) = Changelog::Entry.new(name: name, text: text)

  # The section release.yml reads: from the version's heading to the next "## ".
  def section(text, version)
    lines = text.lines.drop_while { !_1.start_with?("## [#{version}]") }.drop(1)
    lines.take_while { !_1.start_with?("## ") }.join
  end

  def test_release_puts_the_entries_and_the_held_lines_under_the_version
    released = Changelog.release(OLD, [entry("b.md", "- New b.\n"), entry("a.md", "- New a.\n  More of a.\n")], "0.4.0", "2026-12-20")
    assert_equal <<~MD, released
      # Changelog

      ## [Unreleased]

      ## [0.4.0] - 2026-12-20

      - New b.
      - New a.
        More of a.
      - Held a.
      - Held b.

      ## [0.3.0] - 2026-12-13

      - Old.
    MD
  end

  def test_release_keeps_every_line_and_leaves_unreleased_empty
    Hegel.test(test_cases: 60, seed: 1532) do |tc|
      count = tc.draw(integers(min_value: 0, max_value: 4))
      texts = Array.new(count) do |i|
        more = tc.draw(booleans) ? "  continued #{i}\n" : ""
        "- entry #{i}\n#{more}"
      end
      held = tc.draw(booleans) ? "- Held.\n" : ""
      old = "# Changelog\n\n## [Unreleased]\n\n#{held}\n## [0.3.0] - 2026-12-13\n\n- Old.\n"
      entries = texts.each_with_index.map { |text, i| entry("#{i}.md", text) }
      if texts.empty? && held.empty?
        assert_raises(ArgumentError) { Changelog.release(old, entries, "0.4.0", "2026-12-20") }
      else
        released = Changelog.release(old, entries, "0.4.0", "2026-12-20")
        assert_equal (texts.join + held).lines.sort, section(released, "0.4.0").lines.reject { _1 == "\n" }.sort
        assert_equal "\n", section(released, "Unreleased")
        assert_equal section(old, "0.3.0"), section(released, "0.3.0")
      end
    end
  end

  def test_release_refuses_a_version_that_is_there
    assert_raises(ArgumentError) { Changelog.release(OLD, [entry("a.md", "- A.\n")], "0.3.0", "2026-12-20") }
  end

  def test_an_entry_is_a_list
    assert_empty Changelog.problems(entry("a.md", "- One.\n  Two.\n\n- Three.\n"))
    assert_equal ["a.md is empty"], Changelog.problems(entry("a.md", "\n"))
    assert_equal ["a.md does not start with \"- \"", "a.md:1 is neither a list item nor indented under one"],
      Changelog.problems(entry("a.md", "### Fixed\n"))
    assert_equal ["a.md:2 is neither a list item nor indented under one"], Changelog.problems(entry("a.md", "- One.\n## [0.9.0]\n"))
  end

  def test_the_command_moves_the_files_into_the_changelog
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "changelog/unreleased"))
      File.write(File.join(dir, "CHANGELOG.md"), OLD)
      File.write(File.join(dir, "changelog/unreleased/a.md"), "- New a.\n")
      File.write(File.join(dir, "changelog/unreleased/.keep"), "")
      out, err = capture_io { assert_equal 0, Changelog.main(["check"], dir) }
      assert_equal "- New a.\n- Held a.\n- Held b.\n", out
      assert_empty err
      capture_io { assert_equal 0, Changelog.main(["release", "0.4.0"], dir) }
      assert_equal ["changelog/unreleased/.keep"], Dir.glob("changelog/unreleased/*", File::FNM_DOTMATCH, base: dir).reject { _1.end_with?("/.") }
      assert_equal "\n- New a.\n- Held a.\n- Held b.\n\n", section(File.read(File.join(dir, "CHANGELOG.md")), "0.4.0")
    end
  end

  def test_the_entries_in_this_repository_are_lists
    assert_empty Changelog.entries.flat_map { Changelog.problems(_1) }
  end
end

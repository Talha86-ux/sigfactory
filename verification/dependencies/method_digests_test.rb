# frozen_string_literal: true

require "minitest/autorun"
require "hegel"
require "json"
require "tmpdir"
require_relative "method_digests"

class MethodDigestsTest < Minitest::Test
  include Hegel::Syntax::Methods

  SHEET = <<~RUBY
    module Paper
      class Sheet
        attr_reader :size

        def fold(times)
          halves = size / 2
          times.times { crease(halves) }
          self
        end

        def crease(at)
          return if at.zero?
          marks << at
        end

        def crease(at, deep)
          marks << [at, deep]
        end

        def self.blank = new

        class << self
          def ruled(lines)
            new.tap { _1.rule(lines) }
          end
        end
      end
    end
  RUBY

  def setup
    @dir = Dir.mktmpdir
    @list = File.join(@dir, "premises.lock.json")
    MethodDigests.lock_path = @list
    MethodDigests.reload
  end

  def teardown
    MethodDigests.lock_path = nil
    MethodDigests.reload
    FileUtils.remove_entry(@dir)
    ENV.delete(MethodDigests::RECORD)
    ENV.delete(MethodDigests::STOPS)
    ENV.delete(MethodDigests::OBSERVED)
    MethodReview.premises = nil if defined?(MethodReview)
  end

  def digests(source) = MethodDigests.methods(source).to_h { [_1.key, _1.digest] }

  def list(entries)
    File.write(@list, JSON.generate({ MethodDigests::FORM => MethodDigests.form_entry }.merge(entries)))
    MethodDigests.reload
  end

  def line_of(text) = SHEET.lines.index { _1.strip == text } + 1

  def test_a_key_is_the_nesting_the_name_and_the_place_among_defs_of_that_name
    assert_equal ["Paper::Sheet#fold@0", "Paper::Sheet#crease@0", "Paper::Sheet#crease@1", "Paper::Sheet.blank@0",
                  "Paper::Sheet::<<self#ruled@0"], MethodDigests.methods(SHEET).map(&:key)
  end

  def test_comments_blank_lines_and_indentation_do_not_change_a_digest
    lines = SHEET.lines
    Hegel.test(test_cases: 50, database: nil) do |tc|
      noisy = lines.flat_map do |line|
        before = tc.draw(sampled_from(["", "\n", "  # a note\n", "# why\n\n"]))
        [before, " " * tc.draw(integers(min_value: 0, max_value: 4)), line]
      end.join
      assert_equal digests(SHEET), digests(noisy)
    end
  end

  def test_a_changed_token_changes_the_digest_of_its_method_alone
    changed = digests(SHEET.sub("size / 2", "size / 3"))
    before = digests(SHEET)
    refute_equal before.fetch("Paper::Sheet#fold@0"), changed.fetch("Paper::Sheet#fold@0")
    assert_equal before.except("Paper::Sheet#fold@0"), changed.except("Paper::Sheet#fold@0")
  end

  def test_a_plain_marker_is_the_first_line_that_is_the_text
    assert_equal line_of("halves = size / 2") - 1, MethodDigests.find(SHEET, "halves = size / 2")
    assert_nil MethodDigests.find(SHEET, "size / 2")
    assert_equal line_of("halves = size / 2") - 1, MethodDigests.find(SHEET, "size / 2", part: true)
    assert_nil MethodDigests.find(SHEET, "a note", part: true)
    assert_nil MethodDigests.find("# marks << at\n", "marks << at", part: true)
  end

  def test_a_scoped_marker_is_looked_up_in_its_method_alone
    assert_equal line_of("marks << at") - 1, MethodDigests.find(SHEET, "Paper::Sheet#crease: marks << at")
    assert_nil MethodDigests.find(SHEET, "Paper::Sheet#fold: marks << at")
    assert_equal line_of("marks << [at, deep]") - 1, MethodDigests.find(SHEET, "Paper::Sheet#crease@1: marks << [at, deep]")
    assert_nil MethodDigests.find(SHEET, "Paper::Sheet#crease: marks << [at, deep]")
    assert_equal line_of("new.tap { _1.rule(lines) }") - 1,
                 MethodDigests.find(SHEET, "Paper::Sheet::<<self#ruled: new.tap { _1.rule(lines) }")
    assert_equal line_of("def self.blank = new") - 1, MethodDigests.find(SHEET, "Paper::Sheet.blank: def self.blank = new")
    assert_nil MethodDigests.find(SHEET, "Paper::Sheet#tear: halves = size / 2")
    # A line of Ruby with a colon in it is not taken for a scoped marker.
    assert_nil MethodDigests::SCOPED.match("rescue ActiveRecord::RecordNotFound: nil")
    assert_nil MethodDigests::SCOPED.match("def fold(times: 1)")
  end

  def test_a_marker_in_a_class_body_names_no_method
    assert_nil MethodDigests.around(SHEET, line_of("attr_reader :size"))
    assert_equal "Paper::Sheet#fold@0", MethodDigests.around(SHEET, line_of("halves = size / 2")).key
    assert MethodDigests.reviewed?("paper-1.0.0", "lib/paper/sheet.rb", SHEET, ["attr_reader :size"], [line_of("attr_reader :size")])
  end

  def test_a_marker_in_a_method_holds_only_while_the_body_is_on_the_list
    marker = "halves = size / 2"
    args = ["lib/paper/sheet.rb", SHEET, [marker], [line_of(marker)]]
    key = "paper lib/paper/sheet.rb Paper::Sheet#fold@0"
    _, err = capture_io { refute MethodDigests.reviewed?("paper-1.0.0", *args) }
    assert_match(/premise stopped: #{Regexp.escape(key)} has the unreviewed body/, err)

    list(key => { "markers" => [marker], "reviewed" => { digests(SHEET).fetch("Paper::Sheet#fold@0") => "paper-1.0.0" } })
    assert_silent { assert MethodDigests.reviewed?("paper-1.0.0", *args) }
    # The same body in a later release needs no new entry.
    assert_silent { assert MethodDigests.reviewed?("paper-1.0.1", *args) }

    changed = SHEET.sub("self\n", "dup\n")
    ENV[MethodDigests::STOPS] = stops = File.join(@dir, "stops.jsonl")
    capture_io { refute MethodDigests.reviewed?("paper-1.1.0", "lib/paper/sheet.rb", changed, [marker], [line_of(marker)]) }
    stop = JSON.parse(File.read(stops))
    assert_equal [key, "paper-1.1.0", [marker]], stop.values_at("key", "gem", "markers")
    assert_equal digests(changed).fetch("Paper::Sheet#fold@0"), stop.fetch("digest")
  end

  def test_a_conformance_may_stand_for_a_body_that_nobody_read_where_a_pipeline_asks
    require_relative "method_review"
    marker = "halves = size / 2"
    other = "marks << at"
    MethodReview.premises = Premises.of("paper/folded.rb", <<~RUBY) + Premises.of("paper/creased.rb", %(module Creased\n  LIST_MARKERS = ["#{other}"].freeze\nend\n))
      module Folded
        OBSERVED_BY = %w[fold_conformance].freeze
        MARKERS = { "paper" => { "lib/paper/sheet.rb" => ["#{marker}"] } }.freeze
      end
    RUBY
    args = ["paper-1.0.0", "lib/paper/sheet.rb", SHEET, [marker], [line_of(marker)]]
    key = "paper lib/paper/sheet.rb Paper::Sheet#fold@0"
    digest = digests(SHEET).fetch("Paper::Sheet#fold@0")
    # No pipeline will answer, so the body needs a reader.
    capture_io { refute MethodDigests.reviewed?(*args) }

    ENV[MethodDigests::OBSERVED] = questions = File.join(@dir, "questions.jsonl")
    assert_silent { assert MethodDigests.reviewed?(*args) }
    assert_equal [{ "key" => key, "digest" => digest, "gem" => "paper-1.0.0", "markers" => [marker],
                    "observers" => { "paper/folded.rb" => ["fold_conformance"] } }], File.readlines(questions).map { JSON.parse(_1) }

    # A contract that names no conformance stops as before, and asks nothing.
    capture_io { refute MethodDigests.reviewed?("paper-1.0.0", "lib/paper/sheet.rb", SHEET, [other], [line_of(other)]) }
    assert_equal 1, File.readlines(questions).size

    # A body that was read and refused is not a question.
    list(key => { "markers" => [marker], "reviewed" => {}, "refused" => { digest => "It drops the last fold." } })
    capture_io { refute MethodDigests.reviewed?(*args) }
    assert_equal 1, File.readlines(questions).size

    # A reviewed body asks nothing.
    list(key => { "markers" => [marker], "reviewed" => { digest => "paper-1.0.0" } })
    assert_silent { assert MethodDigests.reviewed?(*args) }
    assert_equal 1, File.readlines(questions).size
  end

  def test_a_recording_run_writes_each_reached_method_and_stops_nothing
    ENV[MethodDigests::RECORD] = record = File.join(@dir, "record.jsonl")
    marker = "marks << at"
    assert_silent { assert MethodDigests.reviewed?("paper-1.0.0", "lib/paper/sheet.rb", SHEET, [marker], [line_of(marker)]) }
    assert_equal ["paper lib/paper/sheet.rb Paper::Sheet#crease@0"], File.readlines(record).map { JSON.parse(_1).fetch("key") }
  end

  def test_a_gem_id_gives_its_name
    assert_equal "activerecord", MethodDigests.gem_name("activerecord-8.1.4.1")
    assert_equal "turbo-rails", MethodDigests.gem_name("turbo-rails-2.0.23")
    assert_equal "nokogiri", MethodDigests.gem_name("nokogiri-1.19.3-x86_64-linux-gnu")
    assert_equal "rails", MethodDigests.gem_name("rails-439aad5ac9b0")
  end
end

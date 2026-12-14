# frozen_string_literal: true

require "minitest/autorun"
require "digest"
require "json"
require "rubygems/package"
require "stringio"
require "tmpdir"
require "zlib"
require_relative "method_review"

# Runs the review of an invented gem, paper, through three releases: 1.0.0
# is the one the conformances pass on, 1.1.0 changes the body of a method a
# marker sits in, and 1.2.0 drops the marker's line.
class MethodReviewTest < Minitest::Test
  PATH = "lib/paper/sheet.rb"
  KEY = "paper #{PATH} Paper::Sheet#fold@0".freeze
  CONTRACT = <<~RUBY
    module PaperContract
      MARKERS = { "paper" => {
        "lib/paper/sheet.rb" => ["Paper::Sheet#fold: halves = size / 2", "attr_reader :size"]
      } }.freeze
    end
  RUBY
  SHEET = <<~RUBY
    module Paper
      class Sheet
        attr_reader :size

        def fold(times)
          halves = size / 2
          times.times { crease(halves) }
          self
        end
      end
    end
  RUBY
  CHANGED = SHEET.sub("  self\n", "  dup\n")
  # The marker's line, word for word, in a method written before the one
  # the contract reads.
  STRAY = SHEET.sub("    def fold", "    def tear\n      halves = size / 2\n    end\n\n    def fold")
  LOST = SHEET.sub("halves = size / 2", "halves = size.fdiv(2)")

  def setup
    @dir = Dir.mktmpdir
    @cache = File.join(@dir, "cache")
    Dir.mkdir(@cache)
    MethodDigests.lock_path = File.join(@dir, "premises.lock.json")
    MethodDigests.reload
    MethodReview.premises = Premises.of("paper/contract.rb", CONTRACT)
    @locks = { "1.0.0" => SHEET, "1.1.0" => CHANGED, "1.2.0" => LOST, "1.3.0" => STRAY }.to_h do |version, source|
      [version, release(version, source)]
    end
  end

  def teardown
    MethodDigests.lock_path = nil
    MethodDigests.reload
    MethodReview.premises = nil
    FileUtils.remove_entry(@dir)
  end

  # Writes paper-VERSION.gem into the cache and gives a lock that pins it.
  def release(version, source)
    data = StringIO.new
    gz = Zlib::GzipWriter.new(data)
    Gem::Package::TarWriter.new(gz) { |tar| tar.add_file_simple(PATH, 0o644, source.bytesize) { _1.write(source) } }
    gz.finish
    file = File.join(@cache, "paper-#{version}.gem")
    File.open(file, "wb") do |io|
      Gem::Package::TarWriter.new(io) { |tar| tar.add_file_simple("data.tar.gz", 0o644, data.string.bytesize) { _1.write(data.string) } }
    end
    lock = File.join(@dir, "Gemfile-#{version}.lock")
    File.write(lock, <<~LOCK)
      GEM
        remote: https://rubygems.org/
        specs:
          paper (#{version})

      PLATFORMS
        ruby

      DEPENDENCIES
        paper

      CHECKSUMS
        paper (#{version}) sha256=#{Digest::SHA256.file(file).hexdigest}

      BUNDLED WITH
         4.0.18
    LOCK
    lock
  end

  def digest(source) = MethodDigests.methods(source).find { _1.key == "Paper::Sheet#fold@0" }.digest

  def open_keys(version) = MethodReview.unreviewed(@locks.fetch(version), @cache).first.map(&:key)

  def stopped(&) = capture_io { assert_raises(SystemExit, &) }.last

  def test_a_baseline_lists_the_methods_the_markers_sit_in
    assert_equal [KEY], open_keys("1.0.0")
    assert_equal 1, MethodReview.baseline(@locks.fetch("1.0.0"), @cache)
    entry = MethodReview.read.fetch(KEY)
    # The marker in the class body names no method and is not on the list.
    assert_equal ["Paper::Sheet#fold: halves = size / 2"], entry.fetch("markers")
    assert_equal({ digest(SHEET) => "paper-1.0.0" }, entry.fetch("reviewed"))
    assert_empty open_keys("1.0.0")
    assert_equal 0, MethodReview.baseline(@locks.fetch("1.0.0"), @cache)
    assert_empty MethodReview.faults
  end

  def test_a_changed_body_gets_on_the_list_only_with_a_claim_and_a_note
    MethodReview.baseline(@locks.fetch("1.0.0"), @cache)
    assert_equal [KEY], open_keys("1.1.0")
    # A baseline leaves a changed body of a listed method for a reader.
    assert_equal 0, MethodReview.baseline(@locks.fetch("1.1.0"), @cache)
    assert_equal [KEY], open_keys("1.1.0")

    record = File.join(@dir, "record.jsonl")
    File.write(record, "#{JSON.generate(key: KEY, digest: digest(CHANGED), gem: 'paper-1.1.0', markers: ['halves = size / 2'])}\n")
    assert_match(/these bodies differ from the reviewed ones/, stopped { MethodReview.absorb([record]) })

    note = "The diff changes what fold returns, and the contract takes only the halving."
    assert_match(/has no claim yet/, stopped { MethodReview.accept(@locks.fetch("1.1.0"), @cache, KEY, note:) })
    assert_match(/--note is one line/, stopped { MethodReview.accept(@locks.fetch("1.1.0"), @cache, KEY, note: "ok", claim: "fold halves the size.") })
    assert_equal [KEY], open_keys("1.1.0")

    MethodReview.accept(@locks.fetch("1.1.0"), @cache, KEY, note:, claim: "fold creases the sheet at half its size.")
    entry = MethodReview.read.fetch(KEY)
    assert_equal({ digest(SHEET) => "paper-1.0.0", digest(CHANGED) => "paper-1.1.0" }, entry.fetch("reviewed"))
    assert_equal({ digest(CHANGED) => note }, entry.fetch("notes"))
    assert_empty open_keys("1.1.0")
    assert_empty open_keys("1.0.0")
    assert_empty MethodReview.faults
    assert_match(/not an unreviewed method/, stopped { MethodReview.accept(@locks.fetch("1.1.0"), @cache, KEY, note:) })
  end

  def test_a_refused_body_stays_off_the_list_with_its_reason
    MethodReview.baseline(@locks.fetch("1.0.0"), @cache)
    reason = "fold returns a copy here, and the contract types the receiver."
    MethodReview.refuse(@locks.fetch("1.1.0"), @cache, KEY, note: reason)
    open, _, refused = MethodReview.unreviewed(@locks.fetch("1.1.0"), @cache)
    assert_empty open
    assert_equal [KEY], refused.map(&:key)
    assert_equal({ digest(CHANGED) => reason }, MethodReview.read.dig(KEY, "refused"))
    line = SHEET.lines.index { _1.strip == "halves = size / 2" } + 1
    capture_io { refute MethodDigests.reviewed?("paper-1.1.0", PATH, CHANGED, ["halves = size / 2"], [line]) }
    assert_empty MethodReview.faults
    out, = capture_io { assert_equal 0, MethodReview.diff(@locks.fetch("1.1.0"), [@cache]) }
    assert_includes out, "-- refused #{KEY}"
    assert_includes out, "1 bodies are refused"
  end

  def test_the_diff_shows_a_changed_body_against_the_reviewed_one
    MethodReview.baseline(@locks.fetch("1.0.0"), @cache)
    MethodReview.claim(KEY, "fold creases the sheet at half its size.")
    out, = capture_io { assert_equal 1, MethodReview.diff(@locks.fetch("1.1.0"), [@cache]) }
    assert_includes out, "== #{KEY}"
    assert_includes out, "claim: fold creases the sheet at half its size."
    assert_includes out, "contracts: paper/contract.rb:3"
    assert_includes out, "-      self\n+      dup\n"
    assert_includes out, "1 methods to review"
  end

  def test_the_reached_methods_of_a_lock_are_printed_with_the_bodies_of_its_archives
    assert_equal ["#{KEY} #{digest(SHEET)}\n"], MethodReview.reached_lines(@locks.fetch("1.0.0"), @cache)
    assert_equal ["#{KEY} #{digest(CHANGED)}\n"], MethodReview.reached_lines(@locks.fetch("1.1.0"), @cache)
    assert_empty MethodReview.reached_lines(@locks.fetch("1.2.0"), @cache)
  end

  def test_the_methods_a_named_conformance_ran_need_no_reader
    evidence = File.join(@dir, "evidence")
    Dir.mkdir(evidence)
    File.write(File.join(evidence, "fold_conformance.closure"), "#{KEY} #{digest(CHANGED)}\n")
    File.write(File.join(evidence, "tear_conformance.closure"), "#{KEY} #{digest(SHEET)}\n")
    row = ->(version) { MethodReview.observed(@locks.fetch(version), @cache, evidence).map(&:to_h) }
    # The contract names no conformance.
    assert_equal [{ contract: "paper/contract.rb", conformances: nil, methods: [KEY], ran: [] }], row.("1.1.0")
    MethodReview.premises = Premises.of("paper/contract.rb", CONTRACT.sub("MARKERS", "OBSERVED_BY = %w[fold_conformance].freeze\n  MARKERS"))
    assert_equal [{ contract: "paper/contract.rb", conformances: ["fold_conformance"], methods: [KEY], ran: [KEY] }], row.("1.1.0")
    # The named conformance ran the method with the body of another release.
    assert_equal [{ contract: "paper/contract.rb", conformances: ["fold_conformance"], methods: [KEY], ran: [] }], row.("1.0.0")
  end

  def test_a_marker_whose_line_is_gone_is_lost_and_reaches_no_method
    MethodReview.baseline(@locks.fetch("1.0.0"), @cache)
    open, lost, = MethodReview.unreviewed(@locks.fetch("1.2.0"), @cache)
    assert_empty open
    assert_equal [["paper-1.2.0", PATH, ["Paper::Sheet#fold: halves = size / 2"]]], lost.map { [_1, _2, _3.values] }
  end

  def test_a_scoped_marker_is_not_taken_for_the_same_line_in_another_method
    MethodReview.baseline(@locks.fetch("1.3.0"), @cache)
    assert_equal [KEY], MethodReview.read.keys

    MethodReview.premises = Premises.of("paper/contract.rb", CONTRACT.sub("Paper::Sheet#fold: ", ""))
    assert_equal ["paper #{PATH} Paper::Sheet#tear@0"], open_keys("1.3.0")
  end

  def test_a_run_stop_is_read_like_a_reached_method
    MethodReview.baseline(@locks.fetch("1.0.0"), @cache)
    # A contract whose marker has no path key is seen only when a run reaches it.
    MethodReview.premises = []
    assert_empty open_keys("1.1.0")
    stops = File.join(@dir, "stops.jsonl")
    File.write(stops, "#{JSON.generate(key: KEY, digest: digest(CHANGED), gem: 'paper-1.1.0', markers: ['halves = size / 2'])}\n")
    rows, = MethodReview.unreviewed(@locks.fetch("1.1.0"), @cache, [stops])
    assert_equal [KEY], rows.map(&:key)
    assert_includes rows.first.body, "dup"
  end

  def test_the_reads_of_a_body_are_its_constants_and_its_option_calls
    body = <<~RUBY
      def fold(times, style: Paper.default_style)
        return TABLE.fetch(times) if self.class.strict && config.fast
        raise Paper::TooThick, times unless Limits::MAX.fetch(style) > times.size
        @folds = Array(times).map { crease(_1) }
      end
    RUBY
    assert_equal ["Paper.default_style", "self.class.strict", "config.fast", "TABLE", "Limits::MAX", "Paper::TooThick"],
                 MethodReview.reads(body)
    MethodReview.premises = Premises.of("paper/contract.rb", CONTRACT)
    assert_empty MethodReview.reads_by_contract(@locks.fetch("1.0.0"), @cache)
    release("2.0.0", SHEET.sub("size / 2", "size / Paper::HALF"))
    MethodReview.premises = Premises.of("paper/contract.rb", CONTRACT.sub("size / 2", "size / Paper::HALF"))
    assert_equal({ "paper/contract.rb" => { KEY => ["Paper::HALF"] } },
                 MethodReview.reads_by_contract(File.join(@dir, "Gemfile-2.0.0.lock"), @cache))
  end

  def test_a_method_with_no_claim_and_a_marker_with_no_owner_are_listed_as_work
    MethodReview.baseline(@locks.fetch("1.0.0"), @cache)
    assert_equal [KEY], MethodReview.unclaimed(@locks.fetch("1.0.0"), @cache).map(&:key)
    assert_empty MethodReview.unclaimed(@locks.fetch("1.0.0"), @cache, ["paper/other.rb"])
    MethodReview.claim(KEY, "fold creases the sheet at half its size.")
    assert_empty MethodReview.unclaimed(@locks.fetch("1.0.0"), @cache)

    # A marker with its owner, and one in a class body, need no new form.
    assert_empty MethodReview.scoped_forms(@locks.fetch("1.0.0"), @cache)
    MethodReview.premises = Premises.of("paper/contract.rb", CONTRACT.sub("Paper::Sheet#fold: ", ""))
    assert_equal [["paper/contract.rb:3", "halves = size / 2", "Paper::Sheet#fold: halves = size / 2"]],
                 MethodReview.scoped_forms(@locks.fetch("1.0.0"), @cache)
    # The lookup of today decides the owner, also where it is the wrong one.
    assert_equal ["Paper::Sheet#tear: halves = size / 2"], MethodReview.scoped_forms(@locks.fetch("1.3.0"), @cache).map(&:last)
  end

  def test_the_list_is_checked_as_a_record
    sound = { "markers" => ["halves = size / 2"], "reviewed" => { "a" * 64 => "paper-1.0.0" } }
    assert_empty MethodReview.faults("k" => sound)
    {
      "no reviewed or refused body" => sound.merge("reviewed" => {}),
      "a body both reviewed and refused" => sound.merge("refused" => { "a" * 64 => "It drops the halving." }),
      "no marker" => sound.merge("markers" => []),
      "a note for a body that is not reviewed" => sound.merge("claim" => "fold halves.", "notes" => { "b" * 64 => "The same." }),
      "a body accepted from a diff with no claim" => sound.merge("notes" => { "a" * 64 => "The same." }),
      "an unknown field" => sound.merge("owner" => "someone")
    }.each { |fault, entry| assert_equal ["k: #{fault}"], MethodReview.faults("k" => entry) }
  end
end

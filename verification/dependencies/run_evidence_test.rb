# frozen_string_literal: true

require "minitest/autorun"
require "digest"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "active_definitions"
require_relative "run_evidence"

# Runs an invented gem, paper, and reads what the run stood on.
class RunEvidenceTest < Minitest::Test
  PATH = "lib/paper_run/sheet.rb"
  SHEET = <<~RUBY
    module PaperRun
      class Sheet
        def fold(times) = times.zero? ? self : crease(times)

        def crease(at) = [:creased, at]

        def tear = :torn

        define_method(:stamp) { :stamped }
      end
    end
  RUBY

  def setup
    @dir = Dir.mktmpdir
    @root = File.join(@dir, "paper-1.0.0")
    @file = File.join(@root, PATH)
    FileUtils.mkdir_p(File.dirname(@file))
    File.write(@file, SHEET)
    load @file
    @roots = [["#{@root}/", "paper"]]
    @digests = MethodDigests.methods(SHEET).to_h { ["paper #{PATH} #{_1.key}", _1.digest] }
  end

  def teardown
    Object.send(:remove_const, :PaperRun)
    FileUtils.remove_entry(@dir)
  end

  def ran
    trace = RunEvidence::Trace.new
    trace.start
    yield
    trace.stop
  end

  def test_the_closure_is_the_methods_that_ran_with_their_bodies
    sheet = PaperRun::Sheet.new
    methods, unnamed = RunEvidence.closure(ran { sheet.fold(0) }, @roots)
    assert_equal @digests.slice("paper #{PATH} PaperRun::Sheet#fold@0"), methods
    assert_equal 0, unnamed
    # A callee is in the closure only when the arguments of the run reach it.
    methods, = RunEvidence.closure(ran { sheet.fold(2) }, @roots)
    assert_equal ["PaperRun::Sheet#crease@0", "PaperRun::Sheet#fold@0"], methods.keys.map { _1.split(" ", 3).last }
    # A method that define_method made is in no def of its own.
    assert_equal [{}, 1], RunEvidence.closure(ran { sheet.stamp }, @roots)
    # Code outside the gems and the standard library is not in the closure.
    assert_equal [{}, 0], RunEvidence.closure(ran { sheet.tear }, [])
  end

  # Every key here has the same hash, so a Hash compares them with eql? as
  # it does two keys whose hashes meet by chance, which a String hash that
  # changes from one process to the next decides. A call through eql? is
  # left out with what it calls; the same method called by its own name is
  # not, and the trace goes on after eql? returns.
  def test_a_call_a_hash_makes_through_eql_is_not_in_the_closure
    key = File.join(@root, "lib/paper_run/key.rb")
    File.write(key, <<~KEY)
      module PaperRun
        class Key
          def hash = 1

          def ==(other) = other.is_a?(Key)

          def eql?(other) = self == other
        end
      end
    KEY
    load key
    first, second = PaperRun::Key.new, PaperRun::Key.new
    methods, = RunEvidence.closure(ran { { first => 1 }[second] }, @roots)
    assert_equal ["PaperRun::Key#hash@0"], methods.keys.map { _1.split(" ", 3).last }
    methods, = RunEvidence.closure(ran { { first => 1 }[second] && PaperRun::Sheet.new.tear }, @roots)
    assert_equal ["PaperRun::Key#hash@0", "PaperRun::Sheet#tear@0"], methods.keys.map { _1.split(" ", 3).last }
    methods, = RunEvidence.closure(ran { first == second }, @roots)
    assert_equal ["PaperRun::Key#==@0"], methods.keys.map { _1.split(" ", 3).last }
  end

  # Work of the verifier that an earlier run can leave done, such as an
  # archive install, runs aside: the trace is off while it runs, and on
  # again after it.
  def test_what_runs_aside_is_not_in_the_closure
    sheet = PaperRun::Sheet.new
    trace = RunEvidence::Trace.new
    trace.start
    trace.aside { sheet.tear }
    sheet.fold(0)
    methods, = RunEvidence.closure(trace.stop, @roots)
    assert_equal ["PaperRun::Sheet#fold@0"], methods.keys.map { _1.split(" ", 3).last }
  end

  def test_the_facts_name_a_listed_method_that_ran_with_a_body_off_the_list
    fold, crease = %w[fold crease].map { "paper #{PATH} PaperRun::Sheet##{_1}@0" }
    entry = ->(digest) { { "markers" => ["a line"], "reviewed" => { digest => "paper-1.0.0" } } }
    lock = { fold => entry.(@digests.fetch(fold)), crease => entry.("a" * 64) }
    seen = ran { PaperRun::Sheet.new.fold(1) }
    facts, lines = RunEvidence.facts(seen, lock:, roots: @roots)
    assert_equal RUBY_DESCRIPTION, facts.fetch("ruby")
    assert_equal "listed", facts.dig("definitions", "judged")
    assert_equal({ "active" => 1, "unlisted" => 1 }, facts.dig("definitions", "states"))
    assert_equal({ "form" => TreeDigest.form_name, "methods" => 2, "listed" => 2, "reached" => nil, "ran_unlisted" => [crease], "two_bodies" => [], "in_no_def" => 0 },
                 facts.fetch("closure").except("digest"))
    assert_equal ["#{crease} #{@digests.fetch(crease)}\n", "#{fold} #{@digests.fetch(fold)}\n"], lines
    same, = RunEvidence.facts(seen, lock:, roots: @roots)
    assert_equal facts.dig("closure", "digest"), same.dig("closure", "digest")
    other, = RunEvidence.facts(ran { PaperRun::Sheet.new.fold(0) }, lock:, roots: @roots)
    refute_equal facts.dig("closure", "digest"), other.dig("closure", "digest")
  end

  def test_with_the_reached_methods_the_facts_are_about_those_alone
    fold, crease, tear = %w[fold crease tear].map { "paper #{PATH} PaperRun::Sheet##{_1}@0" }
    entry = ->(digest) { { "markers" => ["a line"], "reviewed" => { digest => "paper-1.0.0" } } }
    # crease is on the list with the body of another release, where a
    # marker sits in it.
    lock = { fold => entry.(@digests.fetch(fold)), crease => entry.("a" * 64), tear => entry.(@digests.fetch(tear)) }
    seen = ran { PaperRun::Sheet.new.fold(1) }
    facts, = RunEvidence.facts(seen, lock:, roots: @roots, reached: @digests.slice(fold))
    assert_equal "reached", facts.dig("definitions", "judged")
    assert_equal({ "active" => 1, "unreached" => 2 }, facts.dig("definitions", "states"))
    assert_equal({ "form" => TreeDigest.form_name, "methods" => 2, "listed" => 2, "reached" => 1, "ran_unlisted" => [], "two_bodies" => [], "in_no_def" => 0 },
                 facts.fetch("closure").except("digest"))
    # The installed file is not the archive's.
    facts, = RunEvidence.facts(seen, lock:, roots: @roots, reached: { fold => "b" * 64 })
    assert_equal [fold], facts.dig("definitions", "displaced").keys
    assert_equal [fold], facts.dig("closure", "ran_unlisted")
    # The lock reaches a body that nobody reviewed.
    facts, = RunEvidence.facts(seen, lock:, roots: @roots, reached: @digests.slice(fold, crease))
    assert_equal({ "active" => 1, "unlisted" => 1, "unreached" => 1 }, facts.dig("definitions", "states"))
    assert_equal [crease], facts.dig("closure", "ran_unlisted")
  end

  def test_the_calls_a_conformance_marks_as_observed_get_their_phase
    conformance = File.join(@dir, "mark_conformance.rb")
    File.write(conformance, <<~RUBY)
      require "set"
      kept = Set.new([1])
      RunEvidence.observing { puts Set[2].include?(2) && kept.include?(1) }
    RUBY
    out = File.join(@dir, "evidence")
    stdout, status = Open3.capture2({ RunEvidence::FOLDER => out }, RbConfig.ruby, "-r", File.expand_path("run_evidence", __dir__), conformance)
    assert status.success?
    assert_equal "true\n", stdout
    phases = File.readlines(File.join(out, "mark_conformance.phases"), chomp: true).to_h { _1.split(" ", 4).values_at(2, 3) }
    assert_equal "both", phases.fetch("Set#initialize@0")
    assert_equal "observed", phases.fetch("Set#include?@0")
    assert_equal File.readlines(File.join(out, "mark_conformance.closure")).size, phases.size
  end

  def test_a_conformance_that_loads_it_first_leaves_its_evidence_when_it_ends
    conformance = File.join(@dir, "fold_conformance.rb")
    File.write(conformance, "require 'set'\nputs Set[1].sum\nexit 0 if fork.nil?\nProcess.wait\nDir.chdir('/')\n")
    out = File.join(@dir, "evidence")
    stdout, status = Open3.capture2({ RunEvidence::FOLDER => out }, RbConfig.ruby, "-r", File.expand_path("run_evidence", __dir__), conformance)
    assert status.success?
    assert_equal "1\n", stdout
    assert_equal %w[fold_conformance.closure fold_conformance.json], Dir.children(out).sort
    facts = JSON.parse(File.read(File.join(out, "fold_conformance.json")))
    assert_equal RUBY_DESCRIPTION, facts.fetch("ruby")
    assert_equal File.readlines(File.join(out, "fold_conformance.closure")).size, facts.dig("closure", "methods")
    assert_empty facts.dig("definitions", "displaced")
    assert_equal "listed", facts.dig("definitions", "judged")

    reached = File.join(@dir, "reached")
    File.write(reached, "")
    # The paths are relative, and the conformance ends in another directory.
    _, status = Open3.capture2({ RunEvidence::FOLDER => "evidence", RunEvidence::REACHED => "reached" }, RbConfig.ruby, "-r", File.expand_path("run_evidence", __dir__), conformance, chdir: @dir)
    assert status.success?
    facts = JSON.parse(File.read(File.join(out, "fold_conformance.json")))
    assert_equal "reached", facts.dig("definitions", "judged")
    assert_equal ["unreached"], facts.dig("definitions", "states").keys

    stdout, stderr, status = Open3.capture3({ RunEvidence::FOLDER => out, RunEvidence::REACHED => "#{reached}.gone" }, RbConfig.ruby, "-r", File.expand_path("run_evidence", __dir__), conformance)
    refute status.success?
    assert_empty stdout, "the conformance must not run"
    assert_match(/SIGFACTORY_REACHED names .*reached\.gone, which is not a file/, stderr)

    stdout, = Open3.capture2({ RunEvidence::FOLDER => "" }, RbConfig.ruby, "-r", File.expand_path("run_evidence", __dir__), "-e", "puts defined?(JSON).inspect")
    assert_equal "nil\n", stdout, "with no folder it must load nothing"
  end

  README = File.expand_path("../README.md", __dir__)

  def test_the_methods_a_child_of_the_conformance_runs_count_for_the_conformance
    conformance = File.join(@dir, "child_conformance.rb")
    # The parent never loads set; each child does, in a restored
    # environment, as a conformance on installed gems does.
    File.write(conformance, <<~RUBY)
      require "open3"
      require "rbconfig"
      2.times do |n|
        out, status = Open3.capture2(*RunEvidence.child({}, RbConfig.ruby, "-e", "require 'set'; File.read(%q(#{README})) if \#{n} == 1; print Set[\#{n}].sum"))
        abort "child failed" unless status.success?
        print out
      end
    RUBY
    out = File.join(@dir, "evidence")
    stdout, status = Open3.capture2({ RunEvidence::FOLDER => out }, RbConfig.ruby, "-r", File.expand_path("run_evidence", __dir__), conformance)
    assert status.success?
    assert_equal "01", stdout
    # One conformance, under its own name, and no part is left.
    assert_equal %w[child_conformance.closure child_conformance.json], Dir.children(out).sort
    closure = File.readlines(File.join(out, "child_conformance.closure"))
    assert closure.any? { _1.start_with?("ruby set.rb Set#") }, "the children's methods are in the closure"
    facts = JSON.parse(File.read(File.join(out, "child_conformance.json")))
    assert_equal closure.size, facts.dig("closure", "methods")
    assert_empty facts.dig("closure", "two_bodies")
    # With no inventory each loaded gem is named with no digest.
    assert facts.fetch("loaded").all? { |id, digest| id.match?(/-\d/) && digest.nil? }
    # The files of the repository the processes met: the harness each
    # loaded, and a file only the second child read.
    files = facts.dig("repository", "files")
    assert_equal Digest::SHA256.file(README).hexdigest, files.fetch("verification/README.md")
    assert files.key?("verification/dependencies/run_evidence.rb")

    # Without the helper the child leaves nothing, as before.
    _, status = Open3.capture2({ RunEvidence::FOLDER => out }, RbConfig.ruby, "-r", File.expand_path("run_evidence", __dir__), "-e", "1")
    assert status.success?
    refute File.readlines(File.join(out, "-e.closure")).any? { _1.start_with?("ruby set.rb") }
  end

  def test_the_loaded_gems_carry_the_digest_of_their_archive
    specs = { "#{@root}/" => "paper-1.0.0", "#{@dir}/ink-2.0.0/" => "ink-2.0.0", "#{@dir}/glue-0.1.0/" => "glue-0.1.0" }
    features = [@file, "#{@dir}/glue-0.1.0/lib/glue.rb", "#{@dir}/glue-0.1.0/lib/glue/stick.rb", "#{@dir}/app/main.rb"]
    inventory = { "paper-1.0.0" => "a" * 64, "ink-2.0.0" => "b" * 64 }
    gems, outside = RunEvidence.loaded(features, specs, inventory)
    # ink is locked and activated, but no file of it was loaded.
    assert_equal({ "paper-1.0.0" => "a" * 64 }, gems)
    # glue is no gem of the lock, such as a default gem or a path gem.
    assert_equal({ "#{@dir}/glue-0.1.0/" => 2 }, outside)
    # Without the inventory, the ids are kept with no digest.
    assert_equal [{ "glue-0.1.0" => nil, "paper-1.0.0" => nil }, {}], RunEvidence.loaded(features, specs, nil)
  end

  # minitest is in the lock of this repository's bundle, not in the
  # inventory: the process names it by the lock it ran on.
  def test_a_gem_of_the_lock_the_process_ran_on_carries_its_checksum
    gemfile = File.expand_path("../../Gemfile", __dir__)
    lock = "#{gemfile}.lock"
    version = File.read(lock)[/^  minitest \((\S+)\) sha256=/, 1]
    checksum = File.read(lock)[/^  minitest \(#{Regexp.escape(version)}\) sha256=(\h{64})$/, 1]
    inventory = File.join(@dir, "gems.json")
    run = lambda do |gems|
      File.write(inventory, JSON.generate("gems" => gems.map { { "id" => _1, "sha256" => _2 } }))
      out = File.join(@dir, "evidence-#{gems.size}")
      env = { RunEvidence::FOLDER => out, RunEvidence::INVENTORY => inventory, "BUNDLE_GEMFILE" => gemfile }
      _, status = Open3.capture2(env, RbConfig.ruby, "-r", File.expand_path("run_evidence", __dir__),
        "-e", "gem 'minitest', '= #{version}'; require 'minitest'", chdir: @dir)
      assert status.success?
      JSON.parse(File.read(File.join(out, "-e.json")))
    end
    facts = run.call({})
    assert_equal checksum, facts.fetch("loaded").fetch("minitest-#{version}")
    assert_equal [Digest::SHA256.file(lock).hexdigest], facts.fetch("locks")
    refute facts.fetch("loaded_outside").keys.any? { _1.include?("/minitest-#{version}/") }
    # When the inventory names the same gem with another digest, neither
    # is taken: the gem is outside, and no result that stood on it is kept.
    facts = run.call({ "minitest-#{version}" => "0" * 64 })
    refute facts.fetch("loaded").key?("minitest-#{version}")
    assert facts.fetch("loaded_outside").keys.any? { _1.include?("/minitest-#{version}/") }
  end

  def test_parts_merge_into_one_closure_and_the_strongest_finding
    fold = "paper #{PATH} PaperRun::Sheet#fold@0"
    crease = "paper #{PATH} PaperRun::Sheet#crease@0"
    parent = { "methods" => { fold => "a" }, "unnamed" => 1, "findings" => [[fold, "absent", nil], [crease, "absent", nil]] }
    child = { "methods" => { fold => "a", crease => "c" }, "unnamed" => 2,
              "findings" => [[fold, "active", nil], [crease, "unlisted", "off the list"]] }
    methods, unnamed, findings, two = RunEvidence.merge([parent, child])
    assert_equal({ crease => "c", fold => "a" }, methods)
    assert_equal 3, unnamed
    assert_equal [[crease, "unlisted", "off the list"], [fold, "active", nil]], findings.map { [_1.key, _1.state, _1.detail] }
    assert_empty two
    # The same method with another body in another child stops the run.
    other = { "methods" => { fold => "b" }, "unnamed" => 0, "findings" => [[fold, "displaced", "again"]] }
    _, _, findings, two = RunEvidence.merge([parent, child, other])
    assert_equal [fold], two
    assert_equal "displaced", findings.find { _1.key == fold }.state
  end
end

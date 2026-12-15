# frozen_string_literal: true

# Holds the form of a conformance to what a contract leans on: a case
# that differs, a case with no input or no answer, and an input with no
# case each stop it, and facts reach the contract only from a run on the
# files the contract stands on. Each test runs a made-up conformance in a
# process of its own, with no application. The tests of a conformance on the
# archives build made-up gems, and install them into temporary folders.

require "minitest/autorun"
require "bundler"
require "digest"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "rubygems/package"
require "rubygems/installer"
require "tmpdir"

class ConformanceTest < Minitest::Test
  FORM = File.expand_path("conformance", __dir__)

  # What a made-up conformance printed, and whether it ended well.
  def run_conformance(body, cases: nil, plan: nil, keywords: "", given: [], postgres: nil, shared: nil)
    Dir.mktmpdir do |folder|
      script = File.join(folder, "stamp_conformance.rb")
      File.write(script, <<~RUBY)
        require #{FORM.inspect}
        Contracts::Conformance.run("stamp", application: false#{keywords}) do |check|
        #{body}
        end
      RUBY
      arguments = []
      { "--cases" => cases, "--plan" => plan && JSON.generate(plan) }.each do |flag, text|
        next unless text
        File.write(File.join(folder, flag.delete("-")), text)
        arguments.push(flag, File.join(folder, flag.delete("-")))
      end
      # No folder of kept installs: a made-up gem is installed for one test.
      # No server either, unless the test names one.
      env = { "SIGFACTORY_INSTALL_CACHE" => nil, "SIGFACTORY_POSTGRES_URL" => postgres }
      env["GEM_PATH"] = ([shared] + Gem.path).join(File::PATH_SEPARATOR) if shared
      printed, errors, status = Open3.capture3(env, RbConfig.ruby, script, *arguments, *given)
      [status.success?, printed, errors]
    end
  end

  CASES = <<~'RUBY'
    check.cases("short text" => "ink", "blank" => "") { |_key, text| text.empty? ? "empty" : "kept #{text.size}" }
  RUBY

  def test_cases_that_match_are_counted
    passed, printed, = run_conformance(CASES + %(check.holds("a string has a size") { "ink".size == 3 }\n), cases: "short text kept 3\nblank empty\n")
    assert passed
    assert_equal({ "seen" => {}, "checks" => 3 }, JSON.parse(printed))
  end

  def test_an_answer_that_differs_stops_the_run
    passed, _, errors = run_conformance(CASES, cases: "short text kept 4\nblank empty\n")
    refute passed
    assert_includes errors, "short text: kept 3, and the model says kept 4"
  end

  # One key with an answer keeps the count above zero, so only the key
  # with none can stop the run.
  def test_a_case_with_no_answer_stops_the_run
    body = %(check.cases("short text" => "ink", "blank" => "") { |_key, text| text.empty? ? [] : "kept \#{text.size}" }\n)
    passed, _, errors = run_conformance(body, cases: "short text kept 3\nblank empty\n")
    refute passed
    assert_includes errors, %(stamp: the case "blank" got no answer to compare with the model's "empty")
    passed, _, errors = run_conformance(body.sub("[]", "nil"), cases: "short text kept 3\nblank empty\n")
    refute passed
    assert_includes errors, %(the case "blank" got no answer)
  end

  def test_a_case_with_no_input_stops_the_run
    passed, _, errors = run_conformance(CASES, cases: "short text kept 3\nblank empty\nlong text kept 9\n")
    refute passed
    assert_includes errors, %(no input for the case "long text kept 9")
  end

  def test_an_input_with_no_case_stops_the_run
    passed, _, errors = run_conformance(CASES, cases: "short text kept 3\n")
    refute passed
    assert_includes errors, "The model printed no case for blank"
  end

  def test_a_fact_that_does_not_hold_stops_the_run
    passed, _, errors = run_conformance(%(check.holds("ink is empty") { "ink".empty? }\n))
    refute passed
    assert_includes errors, "it does not hold that ink is empty"
  end

  def test_a_table_needs_a_database
    passed, _, errors = run_conformance("check.table(:stamps) { |t| t.string :code }\n")
    refute passed
    assert_includes errors, "did not ask for a database"
  end

  # A run that names no Postgres server, such as one for an application
  # on another database, has nothing for the conformance to observe.
  def test_a_conformance_on_postgres_runs_nothing_where_the_run_names_no_server
    passed, printed, = run_conformance(%(raise "ran"\n), keywords: ", database: :postgres")
    assert passed
    assert_equal({ "unresolved" => "the run names no Postgres server" }, JSON.parse(printed))
  end

  # The run's server is for tables the conformance makes. An application
  # would bring a database of its own, with its data.
  def test_a_conformance_on_postgres_boots_no_application
    Dir.mktmpdir do |folder|
      script = File.join(folder, "stamp_conformance.rb")
      File.write(script, %(require #{FORM.inspect}\nContracts::Conformance.run("stamp", database: :postgres) { raise "ran" }\n))
      _, errors, status = Open3.capture3(RbConfig.ruby, script)
      refute status.success?
      assert_includes errors, "stamp asks for the run's Postgres server and boots an application"
    end
  end

  # On a server, with pg in the bundle: the table has a name of the
  # conformance's kind, holds rows while the block runs, and is gone
  # after it, also when the block raises. It skips where the run names
  # no server or this bundle holds no pg, as a run of the form would.
  def test_a_conformance_on_postgres_makes_a_table_of_its_own_and_drops_it
    url = ENV["SIGFACTORY_POSTGRES_URL"]
    skip "no Postgres server for this run" unless url
    body = <<~'RUBY'
      table = check.table(:stamps) { |t| t.datetime :inked_at }
      stamp = Class.new(ActiveRecord::Base) { self.table_name = table }
      stamp.create!(inked_at: nil)
      check.holds("the table is the conformance's own") { table == "sigfactory_conformance_stamps" && stamp.count == 1 }
      check.saw(left: ActiveRecord::Base.connection.table_exists?(table))
    RUBY
    passed, printed, errors = run_conformance(body, keywords: ", database: :postgres, plan: :required", plan: { sources: {} }, postgres: url)
    assert passed, errors
    seen = JSON.parse(printed)
    skip seen["unresolved"] if seen["unresolved"]
    assert_equal [{ "left" => true }, 1], seen.values_at("seen", "checks")
    gone = %(check.holds("an earlier run's table is gone") { !ActiveRecord::Base.connection.table_exists?("sigfactory_conformance_stamps") }\n)
    passed, _, errors = run_conformance(gone + %(check.table(:stamps) { |t| t.string :code }\nraise "stopped"\n), keywords: ", database: :postgres", postgres: url)
    refute passed
    assert_includes errors, "stopped"
    passed, _, errors = run_conformance(gone, keywords: ", database: :postgres", postgres: url)
    assert passed, errors
  end

  def test_facts_need_a_plan
    passed, _, errors = run_conformance("check.saw(size: 3)\n")
    refute passed
    assert_includes errors, "plan: :required"
    passed, _, errors = run_conformance("check.saw(size: 3)\n", keywords: ", plan: :required")
    refute passed
    assert_includes errors, "got no plan"
  end

  # The one gem every Ruby process has loaded, to stand for a gem of the plan.
  LOADED = Gem.loaded_specs.fetch("json")
  FILE = "lib/json.rb"

  def plan(sha256)
    { "lock" => "0" * 64, "sources" => { FILE => { "gem" => LOADED.full_name, "sha256" => sha256 } } }
  end

  def test_facts_come_with_the_plan_they_were_seen_on
    held = plan(Digest::SHA256.file(File.join(LOADED.full_gem_path, FILE)).hexdigest)
    passed, printed, errors = run_conformance(%(require "json"\ncheck.saw(size: 3)\n), plan: held, keywords: ", plan: :required")
    assert passed, errors
    assert_equal held.merge("seen" => { "size" => 3 }, "checks" => 0), JSON.parse(printed)
  end

def test_the_evidence_of_the_files_comes_from_the_plan
  held = plan(Digest::SHA256.file(File.join(LOADED.full_gem_path, FILE)).hexdigest)
  held["sources"][FILE]["stamp"] = "ink"
  passed, printed, errors = run_conformance(%(check.saw(stamp: check.sources.fetch("#{FILE}").fetch("stamp"))\n), plan: held, keywords: ", plan: :required")
  assert passed, errors
  assert_equal({ "stamp" => "ink" }, JSON.parse(printed).fetch("seen"))
  passed, _, errors = run_conformance("check.sources\n")
  refute passed
  assert_includes errors, "plan: :required"
end

  def test_the_question_about_the_application_comes_from_the_plan
    held = plan(Digest::SHA256.file(File.join(LOADED.full_gem_path, FILE)).hexdigest).merge("asked" => { "config/parcels.rb" => %w[red blue] })
    passed, printed, errors = run_conformance(%(check.saw(sizes: check.asked.fetch("config/parcels.rb").map(&:size))\n), plan: held, keywords: ", plan: :required")
    assert passed, errors
    assert_equal held.merge("seen" => { "sizes" => [3, 4] }, "checks" => 0), JSON.parse(printed)
    passed, _, errors = run_conformance("check.asked\n", plan: held.except("asked"), keywords: ", plan: :required")
    refute passed
    assert_includes errors, "its contract has no `asks`"
  end

  def test_the_parts_that_stand_come_from_the_plan
    held = plan(Digest::SHA256.file(File.join(LOADED.full_gem_path, FILE)).hexdigest).merge("parts" => %w[stamps])
    passed, printed, errors = run_conformance("check.saw(stamps: check.part?(:stamps), seals: check.part?(:seals))\n", plan: held, keywords: ", plan: :required")
    assert passed, errors
    assert_equal({ "stamps" => true, "seals" => false }, JSON.parse(printed).fetch("seen"))
    passed, _, errors = run_conformance("check.part?(:stamps)\n", plan: held.except("parts"), keywords: ", plan: :required")
    refute passed
    assert_includes errors, "its contract names none"
  end

  def test_another_loaded_file_runs_nothing
    passed, printed, = run_conformance(%(raise "ran"\n), plan: plan("f" * 64), keywords: ", plan: :required")
    assert passed
    assert_equal({ "unresolved" => "#{FILE} of #{LOADED.full_name} differs from the locked archive" }, JSON.parse(printed))
  end

  def test_a_gem_the_bundle_does_not_hold_runs_nothing
    absent = { "lock" => "0" * 64, "sources" => { FILE => { "gem" => "parcel_post-1.0.0", "sha256" => "f" * 64 } } }
    passed, printed, = run_conformance(%(raise "ran"\n), plan: absent, keywords: ", plan: :required")
    assert passed
    assert_equal({ "unresolved" => "the bundle holds no parcel_post-1.0.0" }, JSON.parse(printed))
  end

  # The head of the contract says which files its conformance does not
  # load, and the plan carries that to the conformance.
  def test_a_file_the_conformance_does_not_load_is_not_looked_for
    absent = { "lock" => "0" * 64, "sources" => { FILE => { "gem" => "parcel_post-1.0.0", "sha256" => "f" * 64, "loaded" => false } } }
    passed, printed, = run_conformance(%(check.saw(ran: true)\n), plan: absent, keywords: ", plan: :required")
    assert passed
    assert_equal absent.merge("seen" => { "ran" => true }, "checks" => 0), JSON.parse(printed)
  end

  def test_an_unresolved_plan_runs_nothing
    passed, printed, = run_conformance(%(raise "ran"\n), plan: { "unresolved" => "missing matching source of parcel_post" }, keywords: ", plan: :required")
    assert passed
    assert_equal({ "unresolved" => "missing matching source of parcel_post" }, JSON.parse(printed))
  end

  STAMP = "module ParcelPost\n  KINDS = %w[plain express].freeze\nend\n"
  BOX = "module LetterBox\n  SLOTS = 2\nend\n"

  # A folder of locked archives with two made-up gems, parcel_post and the
  # letter_box it needs, and the lock that names them.
  def with_archives
    Dir.mktmpdir do |cache|
      build(cache, "letter_box", "2.0.0", "lib/letter_box.rb" => BOX)
      build(cache, "parcel_post", "1.0.0", { "lib/parcel_post.rb" => STAMP }, "letter_box" => "= 2.0.0")
      sums = %w[letter_box-2.0.0 parcel_post-1.0.0].to_h { [_1, Digest::SHA256.file(File.join(cache, "#{_1}.gem")).hexdigest] }
      lock = File.join(cache, "Gemfile.lock")
      File.write(lock, <<~LOCK)
        GEM
          remote: https://rubygems.org/
          specs:
            letter_box (2.0.0)
            parcel_post (1.0.0)
              letter_box (= 2.0.0)

        PLATFORMS
          ruby

        DEPENDENCIES
          parcel_post

        CHECKSUMS
          letter_box (2.0.0) sha256=#{sums.fetch('letter_box-2.0.0')}
          parcel_post (1.0.0) sha256=#{sums.fetch('parcel_post-1.0.0')}

        BUNDLED WITH
           #{Bundler::VERSION}
      LOCK
      yield ["--lock", lock, "--cache", cache]
    end
  end

  def build(cache, name, version, files, needs = {})
    Dir.mktmpdir do |source|
      files.each do |path, text|
        FileUtils.mkdir_p(File.dirname(File.join(source, path)))
        File.write(File.join(source, path), text)
      end
      made = Gem::Specification.new do |spec|
        spec.name, spec.version, spec.summary, spec.authors, spec.files = name, version, "A made-up gem.", ["nobody"], files.keys
        needs.each { |gem, requirement| spec.add_runtime_dependency(gem, requirement) }
      end
      Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) do
        Dir.chdir(source) { Gem::Package.build(made, true) }
      end
      FileUtils.mv(File.join(source, "#{name}-#{version}.gem"), cache)
    end
  end

  def stamp_plan(text = STAMP)
    { "lock" => "0" * 64, "sources" => { "lib/parcel_post.rb" => { "gem" => "parcel_post-1.0.0", "sha256" => Digest::SHA256.hexdigest(text) } } }
  end

  def test_a_conformance_on_the_archives_runs_on_the_locked_gems
    with_archives do |given|
      body = %(require "parcel_post"\nrequire "letter_box"\ncheck.holds("letter_box came too") { LetterBox::SLOTS == 2 }\ncheck.saw(kinds: ParcelPost::KINDS)\n)
      passed, printed, errors = run_conformance(body, plan: stamp_plan, keywords: %(, on: :archives, dependencies_of: %w[parcel_post]), given:)
      assert passed, errors
      assert_equal stamp_plan.merge("seen" => { "kinds" => %w[plain express] }, "checks" => 1), JSON.parse(printed)
    end
  end

  def test_a_shared_folder_does_not_offer_other_versions_or_unrelated_gems
    with_archives do |given|
      cache = given.last
      shared = File.join(cache, "shared")
      build(cache, "letter_box", "3.0.0", "lib/letter_box.rb" => BOX)
      build(cache, "parcel_label", "1.0.0", "lib/parcel_label.rb" => "")
      %w[letter_box-3.0.0 parcel_label-1.0.0].each do |name|
        Gem::Installer.at(File.join(cache, "#{name}.gem"), install_dir: shared, wrappers: false).install
      end
      body = <<~SCRIPT
        check.saw(boxes: Gem::Specification.find_all_by_name("letter_box").map(&:full_name),
          labels: Gem::Specification.find_all_by_name("parcel_label").map(&:full_name))
      SCRIPT
      [false, true].each do |only|
        keywords = ", on: :archives, dependencies_of: %w[parcel_post], locked_only: #{only}"
        passed, printed, errors = run_conformance(body, plan: stamp_plan, keywords:, given:, shared:)
        assert passed, errors
        seen = JSON.parse(printed).fetch("seen")
        assert_equal only ? ["letter_box-2.0.0"] : %w[letter_box-2.0.0 letter_box-3.0.0], seen.fetch("boxes").sort
        assert_equal only ? [] : ["parcel_label-1.0.0"], seen.fetch("labels")
      end
    end
  end

  def test_another_file_in_the_archive_runs_nothing
    with_archives do |given|
      passed, printed, errors = run_conformance(%(raise "ran"\n), plan: stamp_plan("other"), keywords: %(, on: :archives, dependencies_of: %w[parcel_post]), given:)
      assert passed, errors
      assert_equal({ "unresolved" => "lib/parcel_post.rb of parcel_post-1.0.0 differs from the locked archive" }, JSON.parse(printed))
    end
  end

  def test_a_gem_that_must_be_installed_and_is_not_runs_nothing
    with_archives do |given|
      passed, printed, errors = run_conformance(%(raise "ran"\n), plan: stamp_plan, keywords: %(, on: :archives, installed: %w[letter_box]), given:)
      assert passed, errors
      assert_equal({ "unresolved" => "the locked letter_box 2.0.0 is not installed as a gem" }, JSON.parse(printed))
    end
  end

  def test_an_unresolved_plan_installs_nothing
    passed, printed, = run_conformance(%(raise "ran"\n), plan: { "unresolved" => "missing matching source of parcel_post" }, keywords: ", on: :archives",
      given: ["--lock", "/nowhere/Gemfile.lock", "--cache", "/nowhere"])
    assert passed
    assert_equal({ "unresolved" => "missing matching source of parcel_post" }, JSON.parse(printed))
  end

  def test_the_archives_need_a_lock_and_a_cache
    passed, _, errors = run_conformance(%(raise "ran"\n), plan: stamp_plan, keywords: ", on: :archives")
    refute passed
    assert_includes errors, "got no --lock and --cache"
  end
end

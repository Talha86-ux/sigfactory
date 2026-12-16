# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "stringio"
require "tmpdir"
require_relative "conformance_cache"

# Keeps the results of an invented conformance that stands on an invented gem,
# paper, in a repository built in the test. The conformance writes its evidence
# as run_evidence.rb does: the gems it loaded, with the archive digest of
# each from the inventory, and the files of the repository it stood on, as
# repository_inputs.rb records them in the run.
class ConformanceCacheTest < Minitest::Test
  INPUTS = File.expand_path("repository_inputs.rb", __dir__)
  CONFORMANCE = <<~RUBY
    require #{INPUTS.inspect}
    RepositoryInputs.watch(File.expand_path("..", __dir__))
    require "json"
    require_relative "fold"
    gems = JSON.parse(File.read(ENV.fetch("SIGFACTORY_INVENTORY"))).fetch("gems").to_h { [_1.fetch("id"), _1.fetch("sha256")] }
    folder = ENV.fetch("SIGFACTORY_RUN_EVIDENCE")
    outside = ENV["SIGFACTORY_OUTSIDE"].to_s.empty? ? {} : { "/opt/vendored/" => 1 }
    loaded = { "paper-1.0" => gems.fetch("paper-1.0") }
    # glue is in the lock of the bundle the conformance runs on, as
    # run_evidence.rb names it from there.
    loaded["glue-0.1.0"] = ENV.fetch("SIGFACTORY_GLUE") if ENV["SIGFACTORY_GLUE"]
    # Written when the process ends, as run_evidence.rb writes it.
    at_exit do
      File.write(File.join(folder, "paper_conformance.json"),
        JSON.generate("ruby" => "invented", "loaded" => loaded, "loaded_outside" => outside, "repository" => RepositoryInputs.record))
      File.write(File.join(folder, "paper_conformance.closure"), "Paper#fold #{"0" * 64}\\n")
    end
    warn ENV["SIGFACTORY_WARN"] if ENV["SIGFACTORY_WARN"]
    exit 1 if ENV["SIGFACTORY_FAIL"]
    puts JSON.generate(fold(File.read(ARGV.fetch(0)), ENV.fetch("SIGFACTORY_CREASE", "1")))
  RUBY

  def setup
    @dir = Dir.mktmpdir
    @root = File.join(@dir, "repo")
    FileUtils.mkdir_p(File.join(@root, "verification"))
    @conformance = File.join(@root, "verification", "paper_conformance.rb")
    File.write(@conformance, CONFORMANCE)
    @helper = File.join(@root, "verification", "fold.rb")
    File.write(@helper, "def fold(plan, crease) = { plan: plan.strip, crease: crease }\n")
    @harness = File.join(@root, "verification", "harness.rb")
    File.write(@harness, "# The evidence harness of the test.\n")
    @plan = File.join(@dir, "plan.json")
    File.write(@plan, "letter\n")
    @cache = File.join(@dir, "cache")
    @evidence = File.join(@dir, "evidence")
    @inventory = File.join(@dir, "gems.json")
    inventory("paper-1.0" => "a" * 64, "ink-1.0" => "b" * 64)
  end

  def teardown = FileUtils.remove_entry(@dir)

  def inventory(gems)
    File.write(@inventory, JSON.generate("gems" => gems.map { |id, sha| { "id" => id, "sha256" => sha } }))
  end

  def env(extra = {})
    { "SIGFACTORY_RUN_EVIDENCE" => @evidence, "SIGFACTORY_INVENTORY" => @inventory }.merge(extra)
  end

  # What pipeline/run.sh's conformance function does: fetch, and on a miss
  # run the conformance and keep it when it exited 0.
  def run_conformance(extra = {}, ruby: "ruby 9.9.9", lean: "leanprover/lean4:v9.9.9")
    FileUtils.rm_rf(@evidence)
    FileUtils.mkdir_p(@evidence)
    key = File.join(@dir, "key.json")
    out = StringIO.new
    status = ConformanceCache.fetch(@cache, key, @conformance, [@plan], env: env(extra), out:, root: @root, harness: @harness, server: nil, ruby:, lean:)
    return [:reused, out.string] if status.zero?
    assert_equal ConformanceCache::MISS, status
    stdout, stderr, ran = Open3.capture3(env(extra), RbConfig.ruby, @conformance, @plan)
    if ran.success?
      File.write(stdout_file = File.join(@dir, "stdout"), stdout)
      File.write(stderr_file = File.join(@dir, "stderr"), stderr)
      @reason = ConformanceCache.store(@cache, key, stdout_file, stderr_file, env: env(extra), root: @root)
    end
    [:ran, stdout]
  end

  def test_a_second_run_with_the_same_key_is_reused_with_its_evidence
    first = run_conformance
    assert_equal :ran, first.first
    assert_nil @reason
    kept = File.read(File.join(@evidence, "paper_conformance.closure"))
    second = run_conformance
    assert_equal [:reused, first.last], second
    facts = JSON.parse(File.read(File.join(@evidence, "paper_conformance.json")))
    assert_equal({ "paper-1.0" => "a" * 64 }, facts.fetch("loaded"))
    assert_equal %w[commit time], facts.fetch("reused_from").keys.sort
    assert_equal kept, File.read(File.join(@evidence, "paper_conformance.closure"))
  end

  def test_a_change_to_what_the_conformance_stood_on_runs_it_again
    changes = {
      "the conformance" => -> { File.write(@conformance, "#{CONFORMANCE}# changed\n") },
      "a file it requires" => -> { File.write(@helper, "#{File.read(@helper)}# changed\n") },
      "an argument file" => -> { File.write(@plan, "parcel\n") },
      "a loaded gem's archive" => -> { inventory("paper-1.0" => "c" * 64, "ink-1.0" => "b" * 64) },
      "a variable it reads" => -> { @extra = { "SIGFACTORY_CREASE" => "2" } }
    }
    changes.each do |what, change|
      @extra = {}
      run_conformance
      assert_equal :reused, run_conformance.first, "before: #{what}"
      change.call
      assert_equal :ran, run_conformance(@extra).first, "after a change to #{what}"
      assert_equal :reused, run_conformance(@extra).first, "kept again after a change to #{what}"
    end
    run_conformance
    assert_equal :ran, run_conformance(ruby: "ruby 9.9.10").first, "another Ruby"
    run_conformance
    assert_equal :ran, run_conformance(lean: "leanprover/lean4:v9.9.10").first, "another Lean"
  end

  # A folder kept from run to run loses the entries no run gave back for a
  # while; an entry given back stays, as a fetch marks its use.
  def test_prune_removes_the_entries_no_run_used
    run_conformance
    entry = Dir[File.join(@cache, "*", "*", "*", "entry.json")].fetch(0)
    File.utime(Time.now - 10 * 86_400, Time.now - 10 * 86_400, entry)
    assert_equal 0, ConformanceCache.prune(@cache, before: Time.now - 20 * 86_400)
    assert_equal :reused, run_conformance.first
    assert_equal 0, ConformanceCache.prune(@cache, before: Time.now - 86_400), "the fetch marked its use"
    File.utime(Time.now - 10 * 86_400, Time.now - 10 * 86_400, entry)
    assert_equal 1, ConformanceCache.prune(@cache, before: Time.now - 86_400)
    assert_empty Dir.children(@cache)
    assert_equal :ran, run_conformance.first
  end

  # The root of the installed archives is a folder, and the folders in it
  # are named by what they install, so the root is no part of the key.
  def test_the_root_of_the_installed_archives_is_not_in_the_key
    File.write(@conformance, CONFORMANCE.sub("require \"json\"\n", "require \"json\"\nENV[\"SIGFACTORY_INSTALL_CACHE\"]\n"))
    installed = File.join(@dir, "installed")
    FileUtils.mkdir_p(installed)
    assert_equal :ran, run_conformance({ "SIGFACTORY_INSTALL_CACHE" => installed }).first
    assert_nil @reason
    FileUtils.mkdir_p(other = File.join(@dir, "elsewhere"))
    assert_equal :reused, run_conformance({ "SIGFACTORY_INSTALL_CACHE" => other }).first
  end

  # A run that keeps running a conformance says which input moved.
  def test_a_miss_names_what_differs_from_the_newest_kept_entry
    _, err = capture_io { run_conformance }
    assert_empty err, "nothing was kept before"
    File.write(@helper, "#{File.read(@helper)}# changed\n")
    _, err = capture_io { run_conformance }
    assert_includes err, "conformance cache: ran: paper_conformance: the files of the repository it stood on differ: verification/fold.rb"
    File.write(@conformance, "#{CONFORMANCE}# changed\n")
    _, err = capture_io { run_conformance }
    assert_includes err, "the key differs in files verification/paper_conformance.rb"
    inventory("paper-1.0" => "c" * 64, "ink-1.0" => "b" * 64)
    _, err = capture_io { run_conformance }
    assert_includes err, "the loaded gems differ: paper-1.0"
  end

  # The key holds the files the run met, not every file it could require.
  def test_a_file_the_run_did_not_load_can_change_and_still_be_reused
    spare = File.join(@root, "verification", "spare.rb")
    later = File.join(@root, "verification", "later.rb")
    notes = File.join(@root, "verification", "notes.txt")
    File.write(spare, "# never loaded\n")
    File.write(later, "LATER = 1\n")
    File.write(notes, "letter\n")
    File.write(@helper, <<~RUBY)
      def unused = require_relative("spare")
      def fold(plan, crease)
        require_relative "later"
        { plan: plan.strip, crease: crease, notes: File.read(File.join(__dir__, "notes.txt")).strip }
      end
    RUBY
    assert_equal :ran, run_conformance.first
    assert_nil @reason
    assert_equal :reused, run_conformance.first
    File.write(spare, "# changed, still never loaded\n")
    assert_equal :reused, run_conformance.first, "a file the walk finds and the run never loaded"
    File.write(later, "LATER = 2\n")
    assert_equal :ran, run_conformance.first, "a file a method required, after the conformance began"
    assert_equal :reused, run_conformance.first
    File.write(notes, "parcel\n")
    assert_equal :ran, run_conformance.first, "a file the run read"
    File.write(File.join(@root, "verification", "more.txt"), "")
    assert_equal :reused, run_conformance.first, "a new file nothing listed"
  end

  def test_a_change_to_a_gem_the_conformance_did_not_load_is_still_reused
    run_conformance
    inventory("paper-1.0" => "a" * 64, "ink-1.0" => "d" * 64)
    assert_equal :reused, run_conformance.first
    inventory("paper-1.0" => "a" * 64)
    assert_equal :reused, run_conformance.first, "with the gem gone from the lock"
  end

  def test_a_gem_of_the_conformances_lock_is_judged_by_its_checksum_there
    bundle = File.join(@dir, "bundle")
    FileUtils.mkdir_p(bundle)
    File.write(File.join(bundle, "Gemfile"), "gem \"glue\"\n")
    lock = File.join(bundle, "Gemfile.lock")
    File.write(lock, "CHECKSUMS\n  glue (0.1.0) sha256=#{"e" * 64}\n")
    # No bundler/setup from the test's own bundle: the conformance does not
    # need the invented Gemfile installed.
    extra = { "BUNDLE_GEMFILE" => File.join(bundle, "Gemfile"), "RUBYOPT" => nil, "BUNDLER_SETUP" => nil,
               "BUNDLE_LOCKFILE" => nil, "SIGFACTORY_GLUE" => "e" * 64 }
    assert_equal :ran, run_conformance(extra).first
    assert_nil @reason
    assert_equal :reused, run_conformance(extra).first
    # Another archive of glue is another key.
    File.write(lock, "CHECKSUMS\n  glue (0.1.0) sha256=#{"f" * 64}\n")
    assert_equal :ran, run_conformance(extra).first
    File.write(lock, "CHECKSUMS\n  glue (0.1.0) sha256=#{"e" * 64}\n")
    assert_equal :reused, run_conformance(extra).first
    # A kept run that stood on another glue than the lock names is never a
    # hit.
    other = extra.merge("SIGFACTORY_GLUE" => "0" * 64)
    assert_equal :ran, run_conformance(other).first
    assert_equal :ran, run_conformance(other).first
  end

  def test_a_failed_run_is_not_kept
    assert_equal :ran, run_conformance({ "SIGFACTORY_FAIL" => "1" }).first
    assert_equal :ran, run_conformance({ "SIGFACTORY_FAIL" => "1" }).first
    refute Dir.exist?(@cache)
  end

  def test_a_run_that_loaded_a_gem_the_lock_does_not_hold_is_never_kept
    run_conformance({ "SIGFACTORY_OUTSIDE" => "1" })
    assert_match(/loaded gems the lock does not hold/, @reason)
    assert_equal :ran, run_conformance({ "SIGFACTORY_OUTSIDE" => "1" }).first
  end

  def test_a_premise_stop_on_stderr_is_not_kept
    run_conformance({ "SIGFACTORY_WARN" => "premise stopped: Paper#fold is not the active definition" })
    assert_match(/premise stop/, @reason)
    refute Dir.exist?(@cache)
  end

  def test_a_conformance_the_key_cannot_name_is_run_every_time
    File.write(@helper, "require_relative File.join('fold', 'more')\n")
    error = assert_raises(ConformanceCache::Unkept) { ConformanceCache.key(@conformance, [@plan], env: env, root: @root, harness: @harness, server: nil) }
    assert_match(/requires a computed path/, error.message)
    File.write(@helper, "name = 'SIGFACTORY_' + 'CREASE'\nENV[name]\n")
    error = assert_raises(ConformanceCache::Unkept) { ConformanceCache.key(@conformance, [@plan], env: env, root: @root, harness: @harness, server: nil) }
    assert_match(/computed name/, error.message)
    File.write(@helper, "require_relative '../../outside'\n")
    error = assert_raises(ConformanceCache::Unkept) { ConformanceCache.key(@conformance, [@plan], env: env, root: @root, harness: @harness, server: nil) }
    assert_match(/outside/, error.message)
    writer = File.join(@root, "verification", "writer_conformance.rb")
    File.write(writer, "")
    assert_raises(ConformanceCache::Unkept) { ConformanceCache.key(writer, [], env: env, root: @root, harness: @harness, server: nil) }
  end

  def test_a_required_app_is_keyed_by_every_file_it_holds
    app = File.join(@root, "fixture", "shop")
    FileUtils.mkdir_p(File.join(app, "config"))
    FileUtils.mkdir_p(File.join(app, "tmp"))
    File.write(File.join(app, "Gemfile"), "")
    File.write(File.join(app, "config", "environment.rb"), "")
    File.write(File.join(app, "config", "routes.rb"), "")
    File.write(@helper, "require_relative '../fixture/shop/config/environment'\ndef fold(plan, crease) = plan\n")
    run_conformance
    assert_equal :reused, run_conformance.first
    File.write(File.join(app, "tmp", "cache"), "x")
    assert_equal :reused, run_conformance.first, "tmp is not read at boot"
    File.write(File.join(app, "config", "routes.rb"), "# changed\n")
    assert_equal :ran, run_conformance.first, "a file the boot reads with load, not require"
  end
# The server that runs a conformance in a child of a boot is in every key:
# it is the program of its process, which no record of the run holds.
def test_the_conformance_server_is_in_every_key
  conformance = File.join(ConformanceCache::ROOT, "verification", "contracts", "gems", "activerecord", "flow", "flow_conformance.rb")
  _, _, parts = ConformanceCache.key(conformance, [], env: {})
  assert_equal ["verification/contracts/gems/activerecord/flow/flow_conformance.rb", "verification/dependencies/conformance_server.rb"], parts.fetch("files").keys
end
end

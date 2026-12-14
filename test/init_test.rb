# frozen_string_literal: true

require "test_helper"
require "digest"
require "stringio"

# The files sigfactory init writes when an app has none of them, and what it
# prints. The runs on a copy of the booted shop skip until the fixture's
# bundle and collection are installed; SIGFACTORY_FIXTURE=required turns the
# skip into a failure.
class InitTest < Minitest::Test
  # What sigfactory writes for itself or reads from the app, which a copy
  # that has not met sigfactory yet does not have.
  SET_UP = ["Steepfile", "config/sigfactory.rb", ".sigfactory", "sig/sigfactory"].freeze

  COLLECTION = ["rbs_collection.yaml", "rbs_collection.lock.yaml", ".gem_rbs_collection"].freeze

  NEXT = <<~TEXT
    Add .gem_rbs_collection/ to .gitignore: rbs collection install puts the gems' signatures there.
    From here, sigfactory check prints what is new since the baseline, and sigfactory unchecked lists the query calls sigfactory could not check.
  TEXT

  def test_the_steepfile_checks_the_directories_the_app_has
    assert_equal <<~RUBY, Sigfactory::Init.steepfile(%w[app lib])
      # frozen_string_literal: true

      # sig/ holds the app's own signatures and sig/sigfactory/ the ones
      # sigfactory writes. rbs_collection.yaml brings the gems' signatures.
      target :app do
        signature "sig"
        check "app", "lib"
      end
    RUBY
    assert_includes Sigfactory::Init.steepfile(%w[app], %w[ipaddr net-http]), %(  signature "sig"\n  library "ipaddr", "net-http"\n  check "app"\nend\n)
    assert_equal <<~RUBY, Sigfactory::Init.steepfile([])
      # frozen_string_literal: true

      # sig/ holds the app's own signatures and sig/sigfactory/ the ones
      # sigfactory writes. rbs_collection.yaml brings the gems' signatures.
      target :app do
        signature "sig"
      end
    RUBY
  end

  def test_the_config_shows_an_example_when_every_type_is_known
    assert_equal <<~RUBY, Sigfactory::Init.config([])
      # frozen_string_literal: true

      # sigfactory loads this file when it boots the app to read its models.
      # An attribute type of the app's own reads and takes Ruby types that
      # sigfactory cannot know, so this file declares them.
      # For example:
      # Sigfactory.attribute_type "Money::Type", reads: Money, writes: [Money, Integer]
    RUBY
  end

  # The standard libraries the app leans on are known once the app is
  # read, so a Steepfile init wrote then reads them, and no class of one
  # is left untyped.
  def test_a_steepfile_init_writes_reads_the_standard_libraries_the_app_leans_on
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      bare(dir)
      File.write(File.join(dir, "app/services/carrier_link.rb"), "require \"net/http\"\n\nclass CarrierLink < Net::HTTP\nend\n")
      status, out, = Shop.sigfactory(dir, "init")
      assert_equal 0, status
      assert_includes out, %(wrote Steepfile\nrbs_collection.yaml is already there\nwrote config/sigfactory.rb\nadded library "net-http" to Steepfile\n)
      assert_equal Sigfactory::Init.steepfile(%w[app], %w[net-http]), File.read(File.join(dir, "Steepfile"))
      assert_includes File.read(File.join(dir, "sig/sigfactory/carrier_link.rbs")), "class ::CarrierLink < ::Net::HTTP"
      status, out, = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status
      refute_includes out, "net-http"
    end
  end

  def test_a_bare_app_gets_its_first_check_and_a_second_run_writes_nothing
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      bare(dir)
      status, out, err = Shop.sigfactory(dir, "init")
      assert_equal [0, <<~TEXT + NEXT, "0 diagnostics (35 in the baseline)\n"], [status, out, err]
        wrote Steepfile
        rbs_collection.yaml is already there
        wrote config/sigfactory.rb
        wrote .sigfactory/facts.json (6 models)
        wrote 79 files in sig/sigfactory
        wrote .sigfactory/baseline.json

        Commit Steepfile, rbs_collection.yaml, rbs_collection.lock.yaml, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
      TEXT
      assert_equal Sigfactory::Init.steepfile(%w[app]), File.read(File.join(dir, "Steepfile"))
      assert_equal <<~RUBY, File.read(File.join(dir, "config/sigfactory.rb"))
        # frozen_string_literal: true

        # sigfactory loads this file when it boots the app to read its models.
        # An attribute type of the app's own reads and takes Ruby types that
        # sigfactory cannot know, so this file declares them.
        # sigfactory does not know these: fill in the classes and uncomment each line.
        # Sigfactory.attribute_type "Money::Type", reads: <class a read returns>, writes: [<classes an assignment accepts>]
        # Sigfactory.attribute_type "TypedId::Type", reads: <class a read returns>, writes: [<classes an assignment accepts>]
        # Sigfactory.attribute_type "UpcaseString", reads: <class a read returns>, writes: [<classes an assignment accepts>]
      RUBY
      assert_equal 35, Sigfactory::Workspace.new(dir).baseline&.size
      assert_equal [0, "", "0 diagnostics (35 in the baseline)\n"], Shop.sigfactory(dir, "check", "--frozen")

      before = tree(dir)
      status, out, err = Shop.sigfactory(dir, "init")
      assert_equal [0, <<~TEXT + NEXT, "0 diagnostics (35 in the baseline)\n"], [status, out, err]
        Steepfile is already there
        rbs_collection.yaml is already there
        config/sigfactory.rb is already there
        .sigfactory/facts.json is up to date
        sig/sigfactory is up to date
        .sigfactory/baseline.json is already there

        Commit Steepfile, rbs_collection.yaml, rbs_collection.lock.yaml, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
      TEXT
      assert_equal before, tree(dir)
    end
  end

  # sigfactory does not own the Steepfile, so it says what to add rather than
  # edit it, and keeps no baseline of what it would explain.
  def test_a_steepfile_that_reads_no_sigfactory_signature_is_left_as_it_is
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      bare(dir)
      steepfile = %(target :app do\n  signature "sig/app"\n  check "app"\nend\n)
      File.write(File.join(dir, "Steepfile"), steepfile)
      status, out, err = Shop.sigfactory(dir, "init")
      assert_equal [1, <<~TEXT + NEXT, ""], [status, out, err]
        Steepfile reads no signature in sig/sigfactory; add this line to a target: signature "sig/sigfactory"
        rbs_collection.yaml is already there
        wrote config/sigfactory.rb
        wrote .sigfactory/facts.json (6 models)
        wrote 79 files in sig/sigfactory
        skipped .sigfactory/baseline.json: the Steepfile reads no signature in sig/sigfactory; once that is fixed, run sigfactory baseline

        Commit Steepfile, rbs_collection.yaml, rbs_collection.lock.yaml, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
      TEXT
      assert_equal steepfile, File.read(File.join(dir, "Steepfile"))
      refute File.exist?(File.join(dir, Sigfactory::Workspace::BASELINE))
    end
  end

  # A target that turns the collection off gets the standard libraries the
  # app can call from sigfactory, whatever its Steepfile names. The file is
  # the app's, so init says which line plain Steep needs and leaves it.
  def test_a_steepfile_with_no_collection_is_told_the_libraries_plain_steep_needs
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      bare(dir)
      steepfile = %(target :app do\n  signature "sig"\n  disable_collection\n  library "json"\n  check "app"\nend\n)
      File.write(File.join(dir, "Steepfile"), steepfile)
      status, out, = Shop.sigfactory(dir, "init")
      assert_equal 0, status
      line = out.lines.find { _1.start_with?("Steepfile does not name") } or flunk(out)
      assert_match(/\ASteepfile does not name every standard library the app can call; sigfactory reads them all the same\. For plain Steep, add this line to a target: library "base64", "bigdecimal", /, line)
      assert_includes line, %("date")
      refute_includes line, %("json")
      assert_equal steepfile, File.read(File.join(dir, "Steepfile"))
      libraries = Sigfactory::Facts.load(File.join(dir, Sigfactory::Workspace::FACTS)).libraries or flunk
      assert_equal libraries.loaded, libraries.read
    end
  end

  # The install reaches the network, so a stand-in takes its place: first
  # an offline failure, then a signal, then a command that puts the
  # fixture's lock and collection where `rbs collection install` puts them,
  # and notes the Gemfile it was handed, so the lock is the app's whichever
  # bundle sigfactory runs in.
  def test_a_missing_collection_is_installed_and_a_failed_install_leaves_the_rest_done
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      bare(dir)
      COLLECTION.each { FileUtils.rm_f(File.join(dir, _1)) }

      failing = [RbConfig.ruby, "-e", "warn 'could not reach the source'; exit 3"]
      status, out, err = init(dir, failing)
      assert_equal [1, <<~TEXT + NEXT], [status, out]
        wrote Steepfile
        wrote rbs_collection.yaml
        wrote config/sigfactory.rb
        wrote .sigfactory/facts.json (6 models)
        wrote 46 files in sig/sigfactory
        skipped .sigfactory/baseline.json: rbs_collection.lock.yaml is missing; once that is fixed, run sigfactory baseline

        Commit Steepfile, rbs_collection.yaml, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
      TEXT
      assert_equal <<~TEXT, err
        could not reach the source
        sigfactory: rbs collection install failed (exit 3); run bundle exec rbs collection install, then sigfactory baseline
      TEXT
      assert_equal Sigfactory::Init::COLLECTION_TEXT, File.read(File.join(dir, "rbs_collection.yaml"))
      refute File.exist?(File.join(dir, Sigfactory::Workspace::BASELINE))

      interrupted = [RbConfig.ruby, "-e", "warn 'installing'; Process.kill('TERM', Process.pid)"]
      status, out, err = init(dir, interrupted)
      assert_equal 1, status
      assert_includes out, "skipped .sigfactory/baseline.json"
      assert_equal <<~TEXT, err
        installing
        sigfactory: rbs collection install failed (signal #{Signal.list.fetch("TERM")}); run bundle exec rbs collection install, then sigfactory baseline
      TEXT
      refute File.exist?(File.join(dir, Sigfactory::Workspace::BASELINE))

      installing = [
        RbConfig.ruby, "-rfileutils", "-e",
        "FileUtils.cp(ARGV[0], 'rbs_collection.lock.yaml'); File.symlink(ARGV[1], '.gem_rbs_collection'); " \
        "File.write('.install-gemfile', ENV.fetch('BUNDLE_GEMFILE'))",
        File.join(Shop::DIR, "rbs_collection.lock.yaml"), File.join(Shop::DIR, ".gem_rbs_collection")
      ]
      status, out, err = init(dir, installing)
      assert_equal [0, <<~TEXT + NEXT, "0 diagnostics (35 in the baseline)\n"], [status, out, err]
        Steepfile is already there
        rbs_collection.yaml is already there
        installed the RBS collection
        config/sigfactory.rb is already there
        wrote .sigfactory/facts.json (6 models)
        wrote 54 files in sig/sigfactory
        wrote .sigfactory/baseline.json

        Commit Steepfile, rbs_collection.yaml, rbs_collection.lock.yaml, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
      TEXT
      assert_equal File.join(dir, "Gemfile"), File.read(File.join(dir, ".install-gemfile"))
    end
  end

  def test_init_outside_an_app_writes_nothing
    Dir.mktmpdir do |dir|
      assert_equal [1, "", "sigfactory: there is no bin/rails in #{File.realpath(dir)}; run sigfactory from the app's root\n"],
                   Shop.sigfactory(File.realpath(dir), "init")
      assert_empty Dir.children(dir)
    end
  end

  private

  # A copy of the shop as it was before sigfactory: its bundle, database,
  # and RBS collection, and none of what sigfactory writes.
  def bare(dir)
    Shop.copy(dir, database: true)
    SET_UP.each { FileUtils.rm_rf(File.join(dir, _1)) }
  end

  # init in this process, with the stand-in for `rbs collection install`.
  def init(dir, install)
    out = StringIO.new
    err = StringIO.new
    status = Sigfactory::CLI.new(stdout: out, stderr: err, root: dir, install: install).run(["init"])
    [status, out.string, err.string]
  end

  # Every file's text and modification time, so a rewrite of the same text
  # shows too.
  def tree(dir)
    Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).sort.filter_map do |path|
      full = File.join(dir, path)
      [path, Digest::SHA256.file(full).hexdigest, File.mtime(full)] if File.file?(full) && !File.symlink?(full)
    end
  end
end

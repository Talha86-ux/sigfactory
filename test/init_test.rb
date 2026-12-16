# frozen_string_literal: true

require "test_helper"
require "digest"

# The files sigfactory init writes when an app has none of them, and what it
# prints. The shop has no RBS collection, and init gives it none; some
# tests give the copy the collection first, as an app that keeps one of
# its own, which init leaves as it is. The runs on a copy of the booted
# shop skip until the fixture's bundle is installed, and the ones that
# check against the collection until that is installed too;
# SIGFACTORY_FIXTURE=required and SIGFACTORY_COLLECTION=required turn the
# skips into failures.
class InitTest < Minitest::Test
  # What sigfactory writes for itself or reads from the app, which a copy
  # that has not met sigfactory yet does not have.
  SET_UP = ["Steepfile", "config/sigfactory.rb", ".sigfactory", "sig/sigfactory"].freeze

  COLLECTION = ["rbs_collection.yaml", "rbs_collection.lock.yaml", ".gem_rbs_collection"].freeze

  # The diagnostics the first baseline shelves for the shop with no
  # collection.
  NO_COLLECTION_BASELINE = 38

  NEXT = <<~TEXT
    From here, sigfactory check prints what is new since the baseline, and sigfactory unchecked lists the query calls sigfactory could not check.
  TEXT

  def test_the_steepfile_checks_the_directories_the_app_has
    assert_equal <<~RUBY, Sigfactory::Init.steepfile(%w[app lib])
      # frozen_string_literal: true

      # sig/ holds the app's own signatures and sig/sigfactory/ the ones
      # sigfactory writes, for the app and for the gems it leans on.
      target :app do
        signature "sig"
        # What a test helper's require mixes in, as Mocha's stubs on every
        # object, is true in tests only: sigfactory checks the tests with
        # these signatures in a target of their own.
        ignore_signature "sig/sigfactory/_tests"
        check "app", "lib"
      end
    RUBY
    assert_includes Sigfactory::Init.steepfile(%w[app], %w[ipaddr net-http]), %(  ignore_signature "sig/sigfactory/_tests"\n  library "ipaddr", "net-http"\n  check "app"\nend\n)
    assert_equal <<~RUBY, Sigfactory::Init.steepfile([])
      # frozen_string_literal: true

      # sig/ holds the app's own signatures and sig/sigfactory/ the ones
      # sigfactory writes, for the app and for the gems it leans on.
      target :app do
        signature "sig"
        # What a test helper's require mixes in, as Mocha's stubs on every
        # object, is true in tests only: sigfactory checks the tests with
        # these signatures in a target of their own.
        ignore_signature "sig/sigfactory/_tests"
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
  # is left untyped. With a collection, the one to add is the one its lock
  # does not name.
  def test_a_steepfile_init_writes_reads_the_standard_libraries_the_app_leans_on
    Shop::Collection.require!(self)
    Dir.mktmpdir do |dir|
      bare(dir, collection: true)
      File.write(File.join(dir, "app/services/carrier_link.rb"), "require \"net/http\"\n\nclass CarrierLink < Net::HTTP\nend\n")
      status, out, = Shop.sigfactory(dir, "init")
      assert_equal 0, status
      assert_includes out, %(wrote Steepfile\nwrote config/sigfactory.rb\nadded library "net-http" to Steepfile\n)
      assert_equal Sigfactory::Init.steepfile(%w[app], %w[net-http]), File.read(File.join(dir, "Steepfile"))
      assert_includes File.read(File.join(dir, "sig/sigfactory/carrier_link.rbs")), "class ::CarrierLink < ::Net::HTTP"
      status, out, = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status
      refute_includes out, "net-http"
    end
  end

  # An app that keeps a collection gets its first check against it: the
  # Rails signatures declare the gems' classes, so sigfactory writes far
  # fewer files, and init leaves the collection's files as they are.
  def test_an_app_with_a_collection_gets_its_first_check_and_a_second_run_writes_nothing
    Shop::Collection.require!(self)
    Dir.mktmpdir do |dir|
      bare(dir, collection: true)
      status, out, err = Shop.sigfactory(dir, "init")
      assert_equal [0, <<~TEXT + NEXT, "0 diagnostics (35 in the baseline)\n"], [status, out, err]
        wrote Steepfile
        wrote config/sigfactory.rb
        wrote .sigfactory/facts.json (8 models)
        wrote #{written(dir)} files in sig/sigfactory
        wrote .sigfactory/baseline.json

        Commit Steepfile, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
      TEXT
      assert_operator written(dir), :<, 100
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
        config/sigfactory.rb is already there
        .sigfactory/facts.json is up to date
        sig/sigfactory is up to date
        .sigfactory/baseline.json is already there

        Commit Steepfile, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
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
      libraries = Sigfactory::Facts.load(File.join(dir, Sigfactory::Workspace::FACTS)).libraries or flunk
      assert_equal [1, <<~TEXT + NEXT, ""], [status, out, err]
        Steepfile reads no signature in sig/sigfactory; add this line to a target: signature "sig/sigfactory"
        wrote config/sigfactory.rb
        Steepfile does not name every standard library the app can call; sigfactory reads them all the same. For plain Steep, add this line to a target: library #{libraries.loaded.map(&:inspect).join(", ")}
        wrote .sigfactory/facts.json (8 models)
        wrote #{written(dir)} files in sig/sigfactory
        skipped .sigfactory/baseline.json: the Steepfile reads no signature in sig/sigfactory; once that is fixed, run sigfactory baseline

        Commit Steepfile, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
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

  # An app that never had a collection gets none from init, and nothing is
  # installed: the gems' signatures are written from the booted app, and
  # the Steepfile init wrote names every standard library the app can
  # call, so plain Steep reads what sigfactory reads.
  def test_an_app_with_no_collection_gets_its_first_check_with_none
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      bare(dir)
      status, out, err = Shop.sigfactory(dir, "init")
      libraries = Sigfactory::Facts.load(File.join(dir, Sigfactory::Workspace::FACTS)).libraries or flunk
      assert_includes libraries.loaded, "json"
      assert_equal libraries.loaded, libraries.read
      assert_equal [0, <<~TEXT + NEXT, "0 diagnostics (#{NO_COLLECTION_BASELINE} in the baseline)\n"], [status, out, err]
        wrote Steepfile
        wrote config/sigfactory.rb
        added library #{libraries.loaded.map(&:inspect).join(", ")} to Steepfile
        wrote .sigfactory/facts.json (8 models)
        wrote #{written(dir)} files in sig/sigfactory
        wrote .sigfactory/baseline.json

        Commit Steepfile, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
      TEXT
      assert_operator written(dir), :>, 400
      COLLECTION.each { refute File.exist?(File.join(dir, _1)), _1 }
      assert_equal Sigfactory::Init.steepfile(%w[app], libraries.loaded), File.read(File.join(dir, "Steepfile"))
      assert_equal [0, "", "0 diagnostics (#{NO_COLLECTION_BASELINE} in the baseline)\n"], Shop.sigfactory(dir, "check", "--frozen")

      before = tree(dir)
      status, out, err = Shop.sigfactory(dir, "init")
      assert_equal [0, <<~TEXT + NEXT, "0 diagnostics (#{NO_COLLECTION_BASELINE} in the baseline)\n"], [status, out, err]
        Steepfile is already there
        config/sigfactory.rb is already there
        .sigfactory/facts.json is up to date
        sig/sigfactory is up to date
        .sigfactory/baseline.json is already there

        Commit Steepfile, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
      TEXT
      assert_equal before, tree(dir)
    end
  end

  # A collection of the app's own that is not installed stays the app's to
  # install: that reaches the network, and init does not. It says which
  # command to run, writes what needs no collection, and keeps no baseline
  # of a check that could not read the gems' signatures.
  def test_a_collection_that_is_not_installed_is_left_to_the_app
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      bare(dir, collection: true)
      FileUtils.rm_f(File.join(dir, "rbs_collection.lock.yaml"))
      FileUtils.rm_f(File.join(dir, ".gem_rbs_collection"))
      status, out, err = Shop.sigfactory(dir, "init")
      assert_equal [1, <<~TEXT + NEXT], [status, out]
        wrote Steepfile
        wrote config/sigfactory.rb
        wrote .sigfactory/facts.json (6 models)
        wrote 47 files in sig/sigfactory
        skipped .sigfactory/baseline.json: rbs_collection.lock.yaml is missing; once that is fixed, run sigfactory baseline

        Commit Steepfile, config/sigfactory.rb, .sigfactory/, and sig/sigfactory/.
      TEXT
      assert_equal "sigfactory: rbs_collection.lock.yaml is missing; run bundle exec rbs collection install, then sigfactory baseline\n", err
      assert_equal Sigfactory::Init.steepfile(%w[app]), File.read(File.join(dir, "Steepfile"))
      refute File.exist?(File.join(dir, "rbs_collection.lock.yaml"))
      refute File.exist?(File.join(dir, Sigfactory::Workspace::BASELINE))
    end
  end

  def test_init_outside_an_app_writes_nothing
    Dir.mktmpdir do |dir|
      assert_equal [1, "", "sigfactory: there is no bin/rails and no gemspec in #{File.realpath(dir)}; run sigfactory from the root of a Rails app or of a gem\n"],
                   Shop.sigfactory(File.realpath(dir), "init")
      assert_empty Dir.children(dir)
      # Two gemspecs say neither which gem is the project.
      %w[a b].each { File.write(File.join(dir, "#{_1}.gemspec"), "") }
      assert_equal [1, "", "sigfactory: there is no bin/rails in #{File.realpath(dir)}, and 2 gemspecs; sigfactory reads a project with exactly one\n"],
                   Shop.sigfactory(File.realpath(dir), "init")
      assert_equal %w[a.gemspec b.gemspec], Dir.children(dir).sort
    end
  end

  private

  # A copy of the shop as it was before sigfactory: its bundle and
  # database, and none of what sigfactory writes. With collection, the app
  # keeps an RBS collection of its own.
  def bare(dir, collection: false)
    Shop.copy(dir, database: true)
    SET_UP.each { FileUtils.rm_rf(File.join(dir, _1)) }
    Shop::Collection.name_in(dir) if collection
  end

  # Every file's text and modification time, so a rewrite of the same text
  # shows too.
  # How many signature files sigfactory wrote. The number is read and not
  # stated: it follows what the running Ruby itself defines, which is one
  # file more or less from one Ruby to the next.
  def written(dir) = Dir.glob("sig/sigfactory/**/*.rbs", base: dir).size

  def tree(dir)
    Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).sort.filter_map do |path|
      full = File.join(dir, path)
      [path, Digest::SHA256.file(full).hexdigest, File.mtime(full)] if File.file?(full) && !File.symlink?(full)
    end
  end
end

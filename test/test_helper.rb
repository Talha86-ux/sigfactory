# frozen_string_literal: true

require "minitest/autorun"
require "sigfactory"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

# The invented app under test/fixture/shop, its committed facts, and the
# ways a test reaches it: as files, as a booted app, or through exe/sigfactory.
module Shop
  DIR = File.expand_path("fixture/shop", __dir__)
  EXE = File.expand_path("../exe/sigfactory", __dir__)
  LIB = File.expand_path("../lib", __dir__)
  STUB = File.expand_path("support/rails.rbs", __dir__)

  # The environment of a process outside sigfactory's bundle.
  UNBUNDLED = Bundler.unbundled_env.freeze

  # What sigfactory never copies: the database, logs, and the installed
  # collection, which a copy links to instead.
  LEFT_OUT = %w[db/development.sqlite3 log tmp .gem_rbs_collection].freeze

  def self.facts = @facts ||= Sigfactory::Facts.load(File.join(DIR, Sigfactory::Workspace::FACTS))

  # What the shop's own signature files declare, over the core signatures
  # and the stand-in for the Rails ones: what the committed signatures were
  # written around, as far as a pure test can know it.
  def self.declarations = @declarations ||= Sigfactory::Declarations.read(DIR, [library])

  # The core signatures, the libraries the probes name, and the stand-in.
  def self.library
    loader = RBS::EnvironmentLoader.new
    %w[date bigdecimal].each { loader.add(library: _1, version: nil) }
    loader.add(path: Pathname(STUB))
    loader
  end

  # What the shop's test folder defines, read from its source as sigfactory
  # reads it: the Steepfile checks the folder and the autoloaders never
  # load it.
  def self.outlines = @outlines ||= Sigfactory::Workspace.new(DIR).outlines(facts, Sigfactory::Project.open(DIR).checked_files)

  # The shop's own signature files, by path, as an app keeps them.
  def self.app_signatures = Sigfactory::Declarations.app_files(DIR).to_h { [_1, File.read(File.join(DIR, _1))] }

  # Booting the app needs its bundle, and type checking it needs the Rails
  # signatures of its collection. Neither is there in a fresh checkout.
  def self.missing
    return @missing if defined?(@missing)

    bundled = system(UNBUNDLED, RbConfig.ruby, "-S", "bundle", "check", chdir: DIR, out: File::NULL, err: File::NULL, unsetenv_others: true)
    @missing =
      if !bundled then "the fixture's bundle is not installed (cd test/fixture/shop && bundle install)"
      elsif !File.directory?(File.join(DIR, ".gem_rbs_collection"))
        "the fixture's RBS collection is not installed (cd test/fixture/shop && BUNDLE_GEMFILE=../../../Gemfile bundle exec rbs collection install --frozen)"
      end
  end

  # Skips a test that needs the booted fixture, or fails it when
  # SIGFACTORY_FIXTURE=required says the fixture must be there.
  def self.require!(test)
    reason = missing or return
    test.flunk("SIGFACTORY_FIXTURE=required, but #{reason}") if ENV["SIGFACTORY_FIXTURE"] == "required"
    test.skip(reason)
  end

  # A copy of the fixture to change, with the collection linked rather
  # than copied. With a database, the copy can boot.
  def self.copy(dir, database: false)
    Dir.children(DIR).each do |entry|
      next if LEFT_OUT.include?(entry)

      FileUtils.cp_r(File.join(DIR, entry), dir)
    end
    FileUtils.rm_f(Dir[File.join(dir, "db/*.sqlite3*")])
    collection = File.join(DIR, ".gem_rbs_collection")
    File.symlink(collection, File.join(dir, ".gem_rbs_collection")) if File.directory?(collection)
    FileUtils.cp(@database ||= load_schema, File.join(dir, "db/development.sqlite3")) if database
    dir
  end

  # A database with the shop's schema and no rows, which every copy that
  # boots starts from: loading the schema boots the app, a second a copy.
  def self.load_schema
    dir = Dir.mktmpdir
    at_exit { FileUtils.remove_entry(dir) }
    copy(dir)
    output, status = Open3.capture2e(UNBUNDLED, RbConfig.ruby, "bin/rails", "db:schema:load", chdir: dir, unsetenv_others: true)
    raise "db:schema:load failed in #{dir}:\n#{output}" unless status.success?

    File.join(dir, "db/development.sqlite3")
  end

  # Runs the sigfactory command in dir, in sigfactory's own bundle. Returns the
  # exit status, stdout, and stderr. The command runs in a fork of this
  # process, which has sigfactory loaded: starting Ruby and loading it again
  # took 0.6 s of each of the suite's 48 runs. Shop.exe runs the file a
  # user runs.
  def self.sigfactory(dir, *args)
    out, out_writer = IO.pipe
    err, err_writer = IO.pipe
    pid = fork do
      out.close
      err.close
      $stdout.reopen(out_writer)
      $stderr.reopen(err_writer)
      Dir.chdir(dir)
      status =
        begin
          Sigfactory::CLI.new.run(args)
        rescue SystemExit => e
          e.status
        rescue Exception => e # rubocop:disable Lint/RescueException
          $stderr.puts e.full_message(highlight: false)
          1
        end
      $stdout.flush
      $stderr.flush
      # exit! leaves Minitest's at_exit run to the parent.
      exit!(status)
    end
    out_writer.close
    err_writer.close
    texts = [out, err].map { |io| Thread.new { io.read.tap { io.close } } }.map(&:value)
    [Process.wait2(pid).last.exitstatus, *texts]
  end

  # What `rbs validate` says against the app in dir, of the declarations
  # its sig folder writes, read beside its RBS collection; empty when it
  # says nothing. The command itself validates the collection's every
  # declaration too, which took 18 s and says nothing of sigfactory.
  def self.validation(dir)
    require "rbs/cli"
    options = RBS::CLI::LibraryOptions.new
    options.config_path = Pathname(dir) + "rbs_collection.yaml"
    options.dirs << File.join(dir, "sig")
    env = RBS::Environment.from_loader(options.loader).resolve_type_names
    sig = File.join(dir, "sig", "")
    written = ->(decl) { decl.location&.buffer&.name.to_s.start_with?(sig) }
    tables = {
      class_decls: ->(entry) { entry.each_decl.any?(&written) },
      class_alias_decls: ->(entry) { written.(entry.decl) },
      interface_decls: ->(entry) { written.(entry.decl) },
      constant_decls: ->(entry) { written.(entry.decl) },
      global_decls: ->(entry) { written.(entry.decl) },
      type_alias_decls: ->(entry) { written.(entry.decl) }
    }
    # The command walks its environment's tables and looks other entries
    # up in them, so each table keeps every entry and walks the written.
    narrowed = env.dup
    tables.each do |name, written_entry|
      table = env.public_send(name).dup
      walked = table.select { |_, entry| written_entry.(entry) }
      table.define_singleton_method(:each) { |&block| walked.each(&block) }
      narrowed.define_singleton_method(name) { table }
    end
    command = RBS::CLI::Validate.allocate
    said = StringIO.new
    { env: narrowed, builder: RBS::DefinitionBuilder.new(env: env), validator: RBS::Validator.new(env: env),
      errors: Said.new(said) }.each { |name, value| command.instance_variable_set(:"@#{name}", value) }
    command.run
    said.string
  end

  # Where the command's errors go: a text, not the logger all tests share.
  class Said
    def initialize(io) = @io = io
    def add(error) = @io.puts(error.respond_to?(:detailed_message) ? error.detailed_message(highlight: false) : "#{error.message} (#{error.class})")
    def try = yield
    def finish = 0
  end

  # Runs exe/sigfactory itself in dir, as a user would.
  def self.exe(dir, *args)
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", LIB, EXE, *args, chdir: dir)
    [status.exitstatus, out, err]
  end
end

# A scratch project that type checks Ruby against the signatures of the
# shop's committed facts, the fixture's value classes, and the stand-in for
# the Rails signatures, so it needs neither the app nor the network.
module Probe
  STEEPFILE = <<~RUBY
    target :app do
      signature "sig"
      check "app"
      library "date", "bigdecimal"
    end
  RUBY

  # Each diagnostic Steep reports on the given Ruby, as sigfactory prints it.
  # The shop's own signature files and the given RBS are the app's, so
  # sigfactory leaves out what they declare, as it does in an app. With
  # outlined, the Ruby is read as code the autoloaders do not load, and the
  # checker reads it with the notes Implements adds.
  def self.check(ruby, rbs: "", facts: Shop.facts, app: Shop.app_signatures, untyped: false, outlined: false)
    project(ruby, rbs: rbs, facts: facts, app: app, outlined: outlined) do |project|
      project.diagnostics(untyped: untyped).map do |diagnostic, call|
        (call ? Sigfactory::Diagnosis.rewrite(diagnostic, call, facts) : diagnostic)
      end
    end
  end

  # What sigfactory unchecked reports on the given Ruby.
  def self.unchecked(ruby, rbs: "", facts: Shop.facts, app: Shop.app_signatures)
    project(ruby, rbs: rbs, facts: facts, app: app) { Sigfactory::Unchecked.of(_1.queries, facts) }
  end

  def self.project(ruby, rbs:, facts:, app:, outlined: false)
    Dir.mktmpdir do |dir|
      app.each { write(dir, _1, _2) }
      write(dir, "sig/rails.rbs", File.read(Shop::STUB))
      write(dir, "sig/probe.rbs", rbs)
      write(dir, "app/probe.rb", ruby)
      write(dir, "Steepfile", STEEPFILE)
      project = Sigfactory::Project.open(dir)
      declared = Sigfactory::Declarations.read(dir, project.libraries("sig/sigfactory/x.rbs"))
      outlines = outlined ? Sigfactory::Outline.of(ruby) : []
      Sigfactory::Signatures.of(facts, declared, outlines).each { write(dir, File.join("sig/sigfactory", _1), _2) }
      project.implementing(*Sigfactory::Signatures.known(facts, declared, outlines)) if outlined
      yield project
    end
  end

  def self.write(dir, path, text)
    FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
    File.write(File.join(dir, path), text)
  end
end

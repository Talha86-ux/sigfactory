# frozen_string_literal: true

require "minitest/autorun"
require "sigfactory"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "collection_readers"
require_relative "accept" if ENV["SIGFACTORY_ACCEPT"]

# The invented app under test/fixture/shop, its committed facts, and the
# ways a test reaches it: as files, as a booted app, or through exe/sigfactory.
# The shop has no RBS collection, as an app has after `sigfactory init`;
# Shop::Collection is the same shop with one.
module Shop
  DIR = File.expand_path("fixture/shop", __dir__)
  EXE = File.expand_path("../exe/sigfactory", __dir__)
  LIB = File.expand_path("../lib", __dir__)

  # The environment of a process outside sigfactory's bundle.
  UNBUNDLED = Bundler.unbundled_env.freeze

  # What sigfactory never copies: the database and the logs.
  LEFT_OUT = %w[db/development.sqlite3 log tmp].freeze

  def self.facts = @facts ||= Sigfactory::Facts.load(File.join(DIR, Sigfactory::Workspace::FACTS))

  # What the shop's own signature files declare, over the core signatures
  # and the standard libraries the booted shop said it can call: what the
  # committed signatures were written around.
  def self.declarations = @declarations ||= Sigfactory::Declarations.read(DIR, [library])

  # The core signatures and the standard libraries the facts name, which
  # is all a signature the shop reads comes from but its own files.
  def self.library
    loader = RBS::EnvironmentLoader.new
    (facts.libraries&.loaded || []).each { loader.add(library: _1, version: nil) }
    loader
  end

  # The project of the shop, or of a copy, as the command opens it:
  # reading the standard libraries the facts name, which the Steepfile of
  # an app with no collection does not.
  def self.project(dir = DIR) = Sigfactory::Project.open(dir).tap { _1.reading(facts.libraries&.loaded || []) }

  # What the shop's test folder defines, read from its source as sigfactory
  # reads it: the Steepfile checks the folder and the autoloaders never
  # load it.
  def self.outlines = @outlines ||= Sigfactory::Workspace.new(DIR).outlines(facts, checked)

  # What each module of the shop can call on its self, as sigfactory reads
  # it from the checked files.
  def self.module_calls = @module_calls ||= Sigfactory::Workspace.new(DIR).module_calls(checked)

  def self.checked = @checked ||= Sigfactory::Project.open(DIR).checked_files

  # The shop's own signature files, by path, as an app keeps them.
  def self.app_signatures = Sigfactory::Declarations.app_files(DIR).to_h { [_1, File.read(File.join(DIR, _1))] }

  # Booting the app needs its bundle, which is not there in a fresh
  # checkout.
  def self.missing
    return @missing if defined?(@missing)

    bundled = system(UNBUNDLED, RbConfig.ruby, "-S", "bundle", "check", chdir: DIR, out: File::NULL, err: File::NULL, unsetenv_others: true)
    @missing = ("the fixture's bundle is not installed (cd test/fixture/shop && bundle install)" unless bundled)
  end

  # Skips a test that needs the booted fixture, or fails it when
  # SIGFACTORY_FIXTURE=required says the fixture must be there.
  def self.require!(test)
    reason = missing or return
    test.flunk("SIGFACTORY_FIXTURE=required, but #{reason}") if ENV["SIGFACTORY_FIXTURE"] == "required"
    test.skip(reason)
  end

  # Skips a test whose expected text follows from what Ruby itself
  # defines, such as the facts byte for byte or the files a fresh read of
  # the app writes, on a Ruby other than the one that wrote the committed
  # facts. They hold what Ruby defines where a library adds to it, such as
  # the methods of Pathname and Set, and that differs from one Ruby to the
  # next.
  def self.ruby!(test)
    test.skip("the fixture's facts were written on Ruby #{facts.ruby}, and this is Ruby #{Sigfactory::Inputs::RUBY}") unless facts.ruby == Sigfactory::Inputs::RUBY
  end

  # Makes the facts of a copy say that this Ruby wrote them. sigfactory
  # reads an app again whose facts another Ruby wrote, and most tests do
  # not turn on what Ruby itself defines, so they run on every Ruby
  # sigfactory supports with the facts as committed. Shop.ruby! guards the
  # tests that do.
  def self.written_here(dir)
    return if facts.ruby == Sigfactory::Inputs::RUBY

    path = File.join(dir, Sigfactory::Workspace::FACTS)
    File.write(path, File.read(path).sub(%("ruby": "#{facts.ruby}"), %("ruby": "#{Sigfactory::Inputs::RUBY}")))
  end

  # A copy of the fixture to change. With a database, the copy can boot.
  # With collection, the copy is the shop that keeps an RBS collection.
  def self.copy(dir, database: false, collection: false)
    Dir.children(DIR).each do |entry|
      next if LEFT_OUT.include?(entry)

      FileUtils.cp_r(File.join(DIR, entry), dir)
    end
    FileUtils.rm_f(Dir[File.join(dir, "db/*.sqlite3*")])
    Collection.lay(dir) if collection
    written_here(dir)
    FileUtils.cp(@database ||= load_schema, File.join(dir, "db/development.sqlite3")) if database
    dir
  end

  # The shop with an RBS collection of its own, which sigfactory reads
  # where an app has one: the collection's two files, and the facts the
  # booted shop gives beside them. The signatures of that shop are written
  # from those facts when a test first asks, so only the facts are kept.
  # The pure tests read the facts over a stand-in for the Rails signatures,
  # and need no network; a test that type checks the shop against the
  # collection itself needs it installed.
  module Collection
    DIR = File.expand_path("fixture/collection", __dir__)
    FILES = %w[rbs_collection.yaml rbs_collection.lock.yaml].freeze
    INSTALLED = File.join(DIR, ".gem_rbs_collection")
    STUB = File.expand_path("support/rails.rbs", __dir__)

    def self.facts = @facts ||= Sigfactory::Facts.load(File.join(DIR, "facts.json"))

    # What the shop's own signature files declare, over the core signatures
    # and the stand-in for the Rails ones.
    def self.declarations = @declarations ||= Sigfactory::Declarations.read(Shop::DIR, [library])

    # The core signatures, the libraries the probes name, and the stand-in.
    def self.library
      loader = RBS::EnvironmentLoader.new
      %w[date bigdecimal].each { loader.add(library: _1, version: nil) }
      loader.add(path: Pathname(STUB))
      loader
    end

    # Skips a test that type checks against the installed collection, or
    # fails it when SIGFACTORY_COLLECTION=required says it must be there.
    def self.require!(test)
      CollectionReaders.reached!
      Shop.require!(test)
      return if File.directory?(INSTALLED)

      reason = "the fixture's RBS collection is not installed (cd test/fixture/collection && BUNDLE_GEMFILE=../../../Gemfile bundle exec rbs collection install --frozen)"
      test.flunk("SIGFACTORY_COLLECTION=required, but #{reason}") if ENV["SIGFACTORY_COLLECTION"] == "required"
      test.skip(reason)
    end

    # Gives a copy of the shop the collection's two files, and the
    # installed collection where there is one, linked rather than copied.
    # The facts and signatures in the copy stay those of the shop with no
    # collection, as in an app that has just added one.
    def self.name_in(dir)
      CollectionReaders.reached!
      FILES.each { FileUtils.cp(File.join(DIR, _1), dir) }
      File.symlink(INSTALLED, File.join(dir, ".gem_rbs_collection")) if File.directory?(INSTALLED)
    end

    # Turns a copy of the shop into the shop with the collection: its two
    # files, the installed collection, and the facts and signatures
    # sigfactory writes there.
    def self.lay(dir)
      name_in(dir)
      FileUtils.cp(File.join(DIR, "facts.json"), File.join(dir, Sigfactory::Workspace::FACTS))
      FileUtils.rm_r(File.join(dir, "sig/sigfactory"))
      FileUtils.cp_r(signatures, File.join(dir, "sig/sigfactory")) unless @writing
    end

    # The signatures of the shop with the collection, written once a
    # process from the kept facts. That takes no boot while the facts are
    # the ones the shop gives; facts that an input has left behind would
    # be read again from a copy with no database, so that is refused.
    def self.signatures
      @signatures ||= begin
        dir = Dir.mktmpdir
        at_exit { FileUtils.remove_entry(dir) }
        @writing = true
        Shop.copy(dir, collection: true)
        @writing = false
        status, out, err = Shop.sigfactory(dir, "rbs")
        raise "sigfactory rbs failed in #{dir}:\n#{out}#{err}" unless status.zero?
        raise "test/fixture/collection/facts.json is not what the shop gives now; write it again as AGENTS.md says" if out.include?(Sigfactory::Workspace::FACTS)

        File.join(dir, "sig/sigfactory")
      end
    end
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
  def self.sigfactory(dir, *args, contracts: Sigfactory::Contracts.shipped)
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
          Sigfactory::CLI.new(contracts: contracts).run(args)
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
  # Where the app has no collection, the standard libraries the facts name
  # stand beside the app's files, as sigfactory reads them.
  def self.validation(dir)
    require "rbs/cli"
    options = RBS::CLI::LibraryOptions.new
    config = Pathname(dir) + "rbs_collection.yaml"
    if config.file? then options.config_path = config
    else
      options.config_path = nil
      options.libs.concat(Sigfactory::Workspace.new(dir).facts&.libraries&.loaded || [])
    end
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
# shop's committed facts and the fixture's value classes, so it needs
# neither the app nor the network. With collection, the facts are those of
# the shop with an RBS collection, and a stand-in for the Rails signatures
# is where the collection would be.
module Probe
  STEEPFILE = <<~RUBY
    target :app do
      signature "sig"
      check "app"
    end
  RUBY

  COLLECTION_STEEPFILE = <<~RUBY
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
  def self.check(ruby, rbs: "", collection: false, facts: shop(collection), app: Shop.app_signatures, untyped: false, outlined: false, contracts: [])
    project(ruby, rbs: rbs, facts: facts, app: app, outlined: outlined, collection: collection, contracts: contracts) do |project|
      # As the command does: the code of the probe that the facts say runs
      # before a row is written is read as such.
      files = { "app/probe.rb" => ruby }
      notes, = Sigfactory::Unsaved.notes(files, Sigfactory::Unsaved.reached(files, facts.models))
      project.unsaved_at(notes.group_by(&:path).transform_values { |rows| rows.to_h { [_1.line, Sigfactory::Signatures.unsaved(_1.owner.delete_prefix("::"))] } })
      unsaved = notes.map(&:reached)
      found = project.diagnostics(untyped: untyped).map do |diagnostic, call|
        (call ? Sigfactory::Diagnosis.rewrite(diagnostic, call, facts, Sigfactory::Unsaved.around(diagnostic.path, diagnostic.line, unsaved)) : diagnostic)
      end
      # And the reads a change can make nil after their test.
      pure, read_only = Sigfactory::Signatures.reader_declarations(facts)
      writes = Sigfactory::Contracts.unwritten(contracts, facts.bodies, Sigfactory::Signatures::COLUMN_WRITE) ? {} : Sigfactory::Signatures.column_writes(facts)
      changed = Sigfactory::ChangedReads.of(files, project.calls, pure, read_only, writes).map(&:diagnostic)
      changed.empty? ? found : (found + changed).sort_by { [_1.path, _1.line, _1.column] }
    end
  end

  # What sigfactory unchecked reports on the given Ruby.
  def self.unchecked(ruby, rbs: "", collection: false, facts: shop(collection), app: Shop.app_signatures)
    project(ruby, rbs: rbs, facts: facts, app: app, collection: collection) { Sigfactory::Unchecked.of(_1.queries, facts) }
  end

  def self.shop(collection) = collection ? Shop::Collection.facts : Shop.facts

  def self.project(ruby, rbs:, facts:, app:, outlined: false, collection: false, contracts: [])
    Dir.mktmpdir do |dir|
      app.each { write(dir, _1, _2) }
      write(dir, "sig/rails.rbs", File.read(Shop::Collection::STUB)) if collection
      write(dir, "sig/probe.rbs", rbs)
      write(dir, "app/probe.rb", ruby)
      write(dir, "Steepfile", collection ? COLLECTION_STEEPFILE : STEEPFILE)
      project = Sigfactory::Project.open(dir)
      project.reading(facts.libraries&.loaded || []) unless collection
      declared = Sigfactory::Declarations.read(dir, project.libraries("sig/sigfactory/x.rbs"))
      outlines = outlined ? Sigfactory::Outline.of(ruby) : []
      Sigfactory::Signatures.of(facts, declared, outlines, contracts).each { write(dir, File.join("sig/sigfactory", _1), _2) }
      project.implementing(*Sigfactory::Signatures.known(facts, declared, outlines)) if outlined
      yield project
    end
  end

  def self.write(dir, path, text)
    FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
    File.write(File.join(dir, path), text)
  end
end

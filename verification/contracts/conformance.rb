# frozen_string_literal: true

# The form of a conformance: the part of a contract that runs the gems of a
# booted application and stops the run when they differ from the contract's
# Lean model.
#
#     require_relative "../../../conformance"
#
#     Contracts::Conformance.run("stamp_reader", database: :memory) do |check|
#       check.table(:stamps) { |t| t.string :label }
#       stamp = Class.new(ActiveRecord::Base) { self.table_name = "stamps" }
#       check.cases("blank" => "", "text" => "ink") do |_key, label|
#         check.observing { stamp.new(label:).label.empty? ? "empty" : "text" }
#       end
#       check.holds("a new stamp has no id") { stamp.new.id.nil? }
#     end
#
# It runs in the root of the application and in the application's bundle,
# which may hold neither rbs nor steep. So this file loads the standard
# library and the application, and nothing else of sigfactory, but for
# the one kind below that installs gems.
#
# The pipeline gives it two files, each when the contract has one:
#
#   --cases FILE  the cases that the model printed. A case is a line: the
#                 words of its key, then the words the model expects. The
#                 conformance names an input for each key, so a case the
#                 conformance does not know and a key the model does not
#                 print both stop the run.
#   --plan FILE   the lock and the files that the contract stands on.
#
# It prints one JSON document with the number of checks.
#
# A conformance of a gem that the shop does not hold, or that must not run
# beside the shop's other gems, says `on: :archives`. It then runs in the
# verifier's bundle, with `--lock FILE --cache FOLDER` beside its plan:
# the form installs the locked archive of each gem the contract stands
# on into a folder of its own, and runs the conformance's file again in a
# child Ruby that sees that folder. The block runs in the child alone,
# with each of those gems active at the lock's version, and loads what it
# needs itself. With locked_only: true, the child also limits optional
# gems and indirect dependencies to versions in the lock. Two words name
# more gems:
#
#   installed: %w[railties]         gems the block needs that are installed
#                                   already. The child takes each at the
#                                   lock's version, and the conformance is
#                                   unresolved where one is not there.
#   dependencies_of: %w[minitest]   gems whose locked dependencies are
#                                   installed from the archives too, where
#                                   this Ruby does not have them.
#
#     Contracts::Conformance.run("stamp_reader", on: :archives) do |check|
#       require "parcel_post"
#       check.holds("a stamp has a code") { ParcelPost::Stamp.new.code }
#     end
#
# A conformance can also hand the contract facts about the gems, which the
# contract reads back when it writes (`page.observed`). Such facts must be
# about the files the contract stands on, so that conformance says
# `plan: :required`: its block runs only when each file of the plan is the
# one the bundle loads, and the document then holds the plan's lock and
# sources beside the facts. With other files loaded it prints the reason
# as "unresolved" and runs nothing, and the contract writes nothing.
#
#     Contracts::Conformance.run("stamp_reader", plan: :required) do |check|
#       check.saw(kinds: ParcelPost::Stamp::KINDS)
#     end
#
# A conformance about a database server that is not SQLite, such as how
# Postgres' own types cast a value, says `database: :postgres` and boots
# no application. The form then connects Active Record to the server that
# the run names (SIGFACTORY_POSTGRES_URL). `check.table` makes a table of
# the conformance's own there, under a name that starts with
# `sigfactory_conformance_`, and gives that name; the form drops each such
# table when the block ends. Where the run names no server, or the bundle
# holds no pg, it prints the reason as "unresolved" and runs nothing: an
# application on another database needs no such answer.
#
#     Contracts::Conformance.run("stamp_reader", application: false, database: :postgres) do |check|
#       table = check.table(:stamps) { |t| t.datetime :inked_at }
#       stamp = Class.new(ActiveRecord::Base) { self.table_name = table }
#       check.holds("a stamp that was never inked reads nil") { stamp.new.inked_at.nil? }
#     end
#
# Where the cases depend on the application, the contract reads the
# question from the application's files (`asks`), the plan holds it, and
# the block finds it as `check.asked`, by the file it was read from. The
# document holds it too, and the contract stops a run whose conformance
# answered another question.

require "digest"
require "json"

module Contracts
  class Conformance
    # Runs the block and prints what it saw. It boots the application
    # first, unless `application: false` says the block loads the gems it
    # needs itself. With `database: :memory` the application's database
    # is a new one in memory. With `database: :postgres` there is no
    # application, and the database is the server that the run names.
    # Those are the two places where a conformance may write rows, and
    # there only in tables that it made.
    def self.run(name, application: true, database: nil, plan: nil, on: nil, installed: [], dependencies_of: [], locked_only: false, arguments: ARGV, &block)
      raise "A conformance's database is :memory, :postgres, or none, not #{database.inspect}" unless [nil, :memory, :postgres].include?(database)
      raise "A conformance's plan is :required or none, not #{plan.inspect}" unless [nil, :required].include?(plan)
      raise "A conformance runs on: :archives, or in a bundle with no `on`, not #{on.inspect}" unless [nil, :archives].include?(on)
      raise "#{name} names gems to install and does not run on: :archives" unless on || (installed.empty? && dependencies_of.empty? && !locked_only)
      # On the archives no application is booted, and the gems that are
      # installed are the ones of the plan.
      application, plan = false, :required if on
      raise "#{name} asks for a database in memory and boots no application" if database == :memory && !application
      # An application has a database of its own, with its data. The
      # connection to the run's server must not be one that it also uses.
      raise "#{name} asks for the run's Postgres server and boots an application" if database == :postgres && application
      files = arguments.each_slice(2).to_h
      known = on ? %w[--cases --plan --lock --cache] : %w[--cases --plan]
      raise "usage: #{name}_conformance.rb #{known.map { "[#{_1} FILE]" }.join(' ')}" unless arguments.size.even? && (files.keys - known).empty?
      raise "#{name} hands facts to its contract and got no plan" if plan && !files["--plan"]
      bound = plan ? JSON.parse(File.read(files.fetch("--plan"))) : {}
      return puts JSON.pretty_generate(unresolved: bound.fetch("unresolved")) if on && bound["unresolved"]
      return puts JSON.pretty_generate(Archives.child(name, files, bound, installed, dependencies_of, locked_only)) if on && !ENV[Archives::GEMS]
      missing = on && Archives.activate
      return puts JSON.pretty_generate(unresolved: missing) if missing
      ENV["DATABASE_URL"] = "sqlite3::memory:" if database == :memory
      require File.expand_path("config/environment") if application
      differing = bound["unresolved"] || displaced(bound.fetch("sources", {}))
      differing ||= Postgres.connect if database == :postgres
      return puts JSON.pretty_generate(unresolved: differing) if differing
      check = new(name, files["--cases"], database, !plan.nil?, bound.fetch("sources", {}), bound["asked"], bound["parts"])
      begin
        block.call(check)
      ensure
        check.drop_tables
      end
      puts JSON.pretty_generate(bound.merge(seen: check.seen, checks: check.count))
    end

    # The Postgres server of a run, for a conformance about what that
    # server's types do.
    module Postgres
      # The server the run names, as a URL that holds a database.
      URL = "SIGFACTORY_POSTGRES_URL"

      # The start of the name of each table a conformance makes there, so
      # that it replaces and drops only tables of its own kind.
      OWN = "sigfactory_conformance_"

      # Connects Active Record to the server. Gives why it cannot, or nil.
      def self.connect
        url = ENV[URL] or return "the run names no Postgres server"
        begin
          require "active_record"
          require "pg"
        rescue LoadError => e
          return "the bundle holds no #{e.path}"
        end
        ActiveRecord::Base.establish_connection(url)
        ActiveRecord::Base.logger = nil
        nil
      end
    end

    # Why a file of the plan is not the file the bundle loads, or nil. A
    # file that the contract's head marks `loaded: false` is not looked
    # for: the conformance does what its lines do by itself.
    def self.displaced(sources)
      sources.each do |path, row|
        next if row["loaded"] == false
        gem = Gem.loaded_specs.each_value.find { _1.full_name == row.fetch("gem") }
        return "the bundle holds no #{row.fetch('gem')}" unless gem
        file = File.join(gem.full_gem_path, path)
        return "#{path} of #{gem.full_name} differs from the locked archive" unless
          File.file?(file) && Digest::SHA256.file(file).hexdigest == row.fetch("sha256")
      end
      nil
    end

    # The two sides of a conformance on the archives. The side that the
    # pipeline starts installs the gems and starts the child; the child
    # takes the gems that the first side named.
    module Archives
      # The gems the child takes, each with its version and where it
      # comes from, as JSON.
      GEMS = "SIGFACTORY_CONFORMANCE_GEMS"
      LOCKED = "SIGFACTORY_CONFORMANCE_LOCKED"

      # Starts the conformance's own file again where the locked gems are
      # installed, and gives what it printed.
      def self.child(name, files, bound, installed, dependencies_of, locked_only)
        raise "#{name} runs on the archives and got no --lock and --cache" unless files["--lock"] && files["--cache"]
        require "bundler"
        require "open3"
        require "rbconfig"
        require_relative "../dependencies/inventory"
        require_relative "../dependencies/archive_dependency"
        require_relative "../dependencies/installed_archives"
        lock = File.binread(files.fetch("--lock"))
        cache = files.fetch("--cache")
        locked = Bundler::LockfileParser.new(lock).specs
        stood = bound.fetch("sources").values.map { _1.fetch("gem") }.uniq
        # The installed ones first: one that is not there ends the child
        # before it loads anything.
        gems = installed.filter_map { |gem| (spec = locked.find { _1.name == gem }) && [gem, spec.version.to_s, "installed"] } +
          stood.map { |id| locked.find { _1.full_name == id }.then { [_1.name, _1.version.to_s, "archive"] } }
        archives = stood.map { File.join(cache, "#{_1}.gem") } | ArchiveDependency.closure_archives(lock, cache, dependencies_of)
        # Installing the archives is the verifier's work, and a run that finds
        # them kept (SIGFACTORY_INSTALL_CACHE) skips it, so the trace is off:
        # else the first run would list other methods than the next.
        install = defined?(RunEvidence) ? RunEvidence.method(:aside) : ->(&block) { block.call }
        printed, status = install.call { InstalledArchives.within(archives) do |root|
          Bundler.with_unbundled_env do
            # The gems the child takes as installed come from the bundles
            # that the caller named in GEM_PATH, such as the target's own,
            # which run.sh names. Gem.path here is sigfactory's bundle, and
            # holds them only where that bundle shares a folder with the
            # system's gems.
            outside = ENV.fetch("GEM_PATH", "").split(File::PATH_SEPARATOR).reject(&:empty?)
            command = [{ "GEM_PATH" => ([root] + Gem.path + outside).uniq.join(File::PATH_SEPARATOR), GEMS => JSON.generate(gems) },
              RbConfig.ruby, File.expand_path($PROGRAM_NAME), *files.slice("--cases", "--plan").flat_map { [_1, File.expand_path(_2)] }]
            command.first[LOCKED] = locked_only ? JSON.generate(locked.map { [_1.name, _1.version.to_s] }) : nil
            # The methods the child runs count for this conformance (run_evidence.rb).
            command = RunEvidence.child(*command) if defined?(RunEvidence)
            Open3.capture2(*command)
          end
        end }
        raise "#{name}: the conformance on the locked archives failed" unless status.success?
        JSON.parse(printed)
      end

      # Makes each named gem the one the child loads. Gives the reason
      # when a gem that must be installed already is not there at the
      # lock's version, such as a Rails that the lock takes from git.
      def self.activate
        # Before activating any parent gem, limit what RubyGems can
        # resolve in this child. Keep Ruby's own default libraries when
        # the lock has no entry for them.
        if (pairs = ENV.delete(LOCKED))
          versions = JSON.parse(pairs).group_by(&:first).transform_values { _1.map(&:last) }
          Gem::Specification.all = Gem::Specification.select do |spec|
            allowed = versions[spec.name]
            allowed ? allowed.include?(spec.version.to_s) : spec.default_gem?
          end
        end
        JSON.parse(ENV.fetch(GEMS)).each do |name, version, from|
          gem name, "= #{version}"
        rescue Gem::LoadError
          raise unless from == "installed"
          return "the locked #{name} #{version} is not installed as a gem"
        end
        nil
      end
    end

    attr_reader :count, :seen

    def initialize(name, cases, database, bound, sources = {}, asked = nil, parts = nil)
      @name = name
      @sources = sources
      @asked = asked
      @parts = parts
      @cases = cases
      @database = database
      @bound = bound
      @count = 0
      @seen = {}
      @tables = []
    end

    # The evidence of each file the contract stands on, by path, as the plan
    # holds it: what the block of `stands_on` gave beside the digest, such as
    # the evidence of a file that is in no gem.
    def sources
      raise "#{@name} reads the evidence of its files, so it must run with `plan: :required`" unless @bound
      @sources
    end

    # Whether the lines of one part of the contract (`stands_on ...,
    # part:`) stand on this run's lock, as the plan says. The evidence of
    # a part that stands is among `sources`.
    def part?(name)
      raise "#{@name} asks for a part: its contract names none, or it does not run with `plan: :required`" unless @bound && @parts
      @parts.include?(name.to_s)
    end

    # What the contract asks about the application of this run (`asks` in
    # the contract), by the file each question was read from. The plan
    # holds it, so the conformance reads no file of the application.
    def asked
      raise "#{@name} answers no question: its contract has no `asks`, or it does not run with `plan: :required`" unless @bound && @asked
      @asked
    end

    # Facts about the gems for the contract to read back when it writes:
    # plain values that JSON holds.
    def saw(**facts)
      raise "#{@name} hands facts to its contract, so it must run with `plan: :required`" unless @bound
      @seen.merge!(facts)
    end

    # Runs the block where the run evidence notes each method of a gem that
    # runs. A call of the method a contract reads belongs in such a block, so
    # the evidence says this conformance observed it.
    def observing(&)
      defined?(RunEvidence) ? RunEvidence.observing(&) : yield
    end

    # A table of the conformance's own, with create_table's options, such
    # as `id: false`, and its name. In the database in memory the name is
    # the one given. On the run's Postgres server it starts with what
    # marks a conformance's table: a table of that name that an earlier
    # run left is replaced, and the form drops the table after the block.
    def table(name, **options, &columns)
      raise "#{@name} makes a table and did not ask for a database" unless @database
      ActiveRecord::Schema.verbose = false
      if @database == :postgres
        own = "#{Postgres::OWN}#{name}"
        ActiveRecord::Base.connection.create_table(own, force: true, **options, &columns)
        @tables << own
        return own
      end
      unless ActiveRecord::Base.connection_db_config.database == ":memory:"
        raise "#{@name} needs a database in memory, and the application gave #{ActiveRecord::Base.connection_db_config.database}"
      end
      ActiveRecord::Schema.define { create_table(name, **options, &columns) }
      name.to_s
    end

    # Drops the tables the conformance made on the run's server. The
    # database in memory goes with the process.
    def drop_tables
      @tables.each { ActiveRecord::Base.connection.drop_table(_1, if_exists: true) }
    end

    # Runs each case of the model. The block gets the key and the input named
    # for it, and gives what the gems did, in the model's words: one answer,
    # or a list when one case stands for several values. `on` says what the
    # cases ran on, for a conformance that runs them more than once.
    def cases(table = nil, on: nil, **named)
      # The inputs come as one hash, or written in the call, where Ruby
      # reads `"key" => value` as keywords.
      inputs = table || named
      seen = lines.map do |line|
        key = inputs.keys.select { line == _1 || line.start_with?("#{_1} ") }.max_by(&:size)
        raise "#{@name} has no input for the case #{line.inspect}" unless key
        expected = line.delete_prefix(key).strip
        answers = Array(yield(key, inputs.fetch(key)))
        # A case with no answer compared nothing; nil is said with a value,
        # such as "nil", where Ruby gave nil.
        raise "#{@name}: the case #{key.inspect} got no answer to compare with the model's #{expected.inspect}" if answers.empty?

        answers.each do |actual|
          raise "#{[on, key].compact.join(" ")}: #{actual}, and the model says #{expected}" unless actual == expected
          @count += 1
        end
        key
      end
      missing = inputs.keys - seen
      raise "The model printed no case for #{missing.join(", ")}" unless missing.empty?
    end

    # One fact about the gems that the model leans on and prints no case for.
    def holds(fact)
      raise "#{@name}: it does not hold that #{fact}" unless yield
      @count += 1
    end

    private

    def lines
      raise "#{@name} runs cases and got no file of cases" unless @cases
      @lines ||= File.readlines(@cases, chomp: true).map { _1.split.join(" ") }.reject(&:empty?)
    end
  end
end

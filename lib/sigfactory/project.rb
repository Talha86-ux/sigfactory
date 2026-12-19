# frozen_string_literal: true
# rbs_inline: enabled

require "set"
require "steep"
require_relative "asserted"
require_relative "implements"
require_relative "parameters"
require_relative "diagnosis"
require_relative "registry"
require_relative "results"
require_relative "nil_reads"
require_relative "overloads"
require_relative "signatures"
require_relative "steepfile"
require_relative "templates"
require_relative "rake_files"
require_relative "reassigned"
require_relative "unchecked"

module Sigfactory
  # Takes the errors Steep logs while it checks a file, while a caller
  # collects them: Steep rescues an error of its own in a node or a file,
  # logs it as FATAL with its backtrace, and types the node or the file
  # as untyped. The caller says which file it was and why, and the log
  # stays quiet.
  module SteepErrors
    KEY = :sigfactory_steep_errors #: Symbol

    # Steep's own, which logs the error with its backtrace.
    LOGGED = Steep.method(:log_error) #: Method

    # Runs the block with each error Steep logs put in errors instead.
    # @rbs errors: Array[Exception]
    # @rbs &: () -> untyped
    #: (Array[Exception]) { () -> untyped } -> untyped
    def self.collect(errors)
      previous = Thread.current[KEY] #: Array[Exception]?
      Thread.current[KEY] = errors
      begin
        yield
      ensure
        Thread.current[KEY] = previous
      end
    end

    # Keeps the error where a caller collects them, else logs it as Steep
    # does.
    # @rbs exn: Exception
    # @rbs options: untyped
    #: (Exception, **untyped) -> void
    def self.log(exn, **options)
      errors = Thread.current[KEY] #: Array[Exception]?
      return LOGGED.call(exn, **options) unless errors

      errors << exn
    end
  end

  Steep.define_singleton_method(:log_error, SteepErrors.method(:log).to_proc)

  # Type checks a project from its Steepfile, in process, the way `steep
  # check` does, and hands back each diagnostic with the registry call it
  # sits on. Steep's type check service is not a public API, so this file is
  # the one place that touches it. ScarpProject answers the same from scarp.
  class Project
    # @rbs @plain_inference: bool
    # @rbs @steepfile: String
    # @rbs @libraries: Array[String]
    # @rbs @tests: bool
    # @rbs @apart: bool
    # @rbs @db: bool
    # @rbs @tasks: bool
    # @rbs @config_files: bool
    # @rbs @scripts: bool
    # @rbs @known: ^(String) -> bool
    # @rbs @self_of: ^(String) -> String?
    # @rbs @instance_of: ^(String) -> String?
    # @rbs @unsaved_at: Hash[String, Hash[Integer, String]]
    # @rbs @held_at: Hash[String, Hash[Integer, [String, String]]]
    # @rbs @guarded_at: Hash[String, Hash[Integer, String]]
    # @rbs @raking: bool
    # @rbs @templates: Hash[String, Templates::Read]
    # @rbs @loaded: bool
    # @rbs @checked: Set[Pathname]
    # @rbs @failed: Hash[String, String]
    # The Steepfile's text as the app wrote it while the rounds read it
    # with implicitly_returns_nil! on; nil when they do not.
    # @rbs @unmarked: String?
    # @rbs @alias_builder: untyped

    # The diagnostics about a call's arguments. Any other diagnostic is about
    # something else, even when it sits inside the arguments.
    ARGUMENT_DIAGNOSTICS = [
      "Ruby::ArgumentTypeMismatch",
      "Ruby::UnresolvedOverloading",
      "Ruby::UnexpectedKeywordArgument",
      "Ruby::UnexpectedPositionalArgument",
      "Ruby::InsufficientPositionalArguments"
    ].freeze #: Array[String]

    # A key or a value reaches its call through these nodes only.
    ARGUMENT_PARTS = %i[pair kwargs hash].freeze #: Array[Symbol]

    SEVERITIES = { 1 => "error", 2 => "warning" }.freeze #: Hash[Integer, String]

    # What Steep reports when it raised while it checked a node, and when a
    # file did not parse. Its default severities hide both.
    UNEXPECTED = "Ruby::UnexpectedError" #: String
    NO_METHOD = "Ruby::NoMethod" #: String
    SYNTAX = "Ruby::SyntaxError" #: String

    # The ids of what sigfactory reports about code Steep did not check.
    NOT_CHECKED = "Sigfactory::NotChecked" #: String
    UNTYPED_CALL = "Sigfactory::UntypedCall" #: String

    # The nodes that name a parameter, of a method or of a block.
    PARAMETERS = %i[arg optarg restarg kwarg kwoptarg kwrestarg blockarg shadowarg procarg0].freeze #: Array[Symbol]

    # The nodes that give a local variable a value: a parameter, an
    # assignment, and a pattern.
    BINDINGS = [*PARAMETERS, :lvasgn, :match_var].freeze #: Array[Symbol]

    # What Steep says of a def that no signature declares.
    UNDECLARED_DEFINITION = "Ruby::UndeclaredMethodDefinition" #: String

    # The nodes that open a scope of local variables of their own. A block
    # shares the variables of the scope around it.
    LOCAL_SCOPES = %i[def defs class module sclass].freeze #: Array[Symbol]

    # The app has no Steepfile, so there is nothing to type check.
    class NoSteepfile < StandardError; end

    # Two libraries declare one name, so no signature loads and no file is
    # checked. The message names them and the way to leave one out.
    class LibraryConflict < StandardError; end

    attr_reader :root #: String

    # The libraries the project reads that its Steepfile does not name.
    attr_reader :added_libraries #: Array[String]

    # The files Steep raised an error on when it last checked them, by
    # path, each with what it raised and where. Steep gives the code it
    # raised on, or the whole file, no typing, and says nothing of what
    # that code calls or writes, so none of the file's answers are whole.
    attr_reader :failed #: Hash[String, String]

    # Why the checker does not read test/ and spec/, db/, or the app's other
    # Ruby, although the app turns check_tests, check_db, or check_scripts
    # on, nil when it reads them or every switch is off.
    attr_reader :tests_unread #: String?

    # @rbs root: String
    def initialize(root) #: void
      @plain_inference = false
      @root = File.expand_path(root)
      raise NoSteepfile, "there is no Steepfile in #{@root}" unless File.file?(File.join(@root, "Steepfile"))

      # Steep logs its own reasoning; sigfactory prints diagnostics only.
      Steep.logger.level = ::Logger::FATAL
      @steepfile = File.read(File.join(@root, "Steepfile"), encoding: "UTF-8")
      @steep = steep_of(@steepfile)
      @added_libraries = []
      @libraries = []
      @tests = false
      @apart = false
      @db = false
      @tasks = false
      @config_files = false
      @scripts = false
      @tests_unread = nil
      @known = ->(_) { false } #: ^(String) -> bool
      @self_of = ->(_) {} #: ^(String) -> String?
      @instance_of = ->(_) {} #: ^(String) -> String?
      @unsaved_at = {}
      @held_at = {}
      @guarded_at = {}
      @raking = false
      @templates = {}
      @loaded = false
      @checked = Set.new
      @failed = {}
      @unmarked = nil
    end

    # Reads the signatures of the libraries named too, as if the Steepfile
    # named them, in each target that uses no RBS collection: the booted
    # app says which standard libraries it has loaded, and the Steepfile,
    # which init writes once, cannot. A collection's lock already names the
    # standard libraries of the bundle, some by signatures of its own, and
    # the same library from two places is declared twice. The file on disk
    # stays as it is: both checkers read the text made here.
    # @rbs libraries: Array[String]
    #: (Array[String]) -> void
    def reading(libraries)
      @libraries = libraries
      written = File.read(File.join(@root, "Steepfile"), encoding: "UTF-8")
      plain = steep_of(written)
      missing = lambda do |options|
        named = options.libraries.map { _1.split(":").first }
        options.collection_config_path ? [] : libraries - named
      end #: ^(untyped) -> Array[String]
      shared = plain.targets.any? { _1.target_options.nil? } ? missing.call(plain.global_options) : [] #: Array[String]
      own = plain.targets.select(&:target_options).to_h { [_1.name.to_s, missing.call(_1.target_options)] }
      @steepfile = Steepfile.with_libraries(written, shared, own)
      @steepfile = with_tests(@steepfile) if @tests || @db || @tasks || @scripts || @config_files
      @steep = steep_of(@steepfile)
      @service = nil
      @loaded = false
      @checked.clear
      # A target the text does not show under its name got none.
      @added_libraries = (@steep.targets.flat_map { _1.options.libraries } - plain.targets.flat_map { _1.options.libraries }).uniq.sort
    end

    # Reads the app's test/ and spec/ too, in the one target that checks
    # app/, or as the Steepfile says again: config/sigfactory.rb turns
    # check_tests on, so an app need not change its own Steepfile, which
    # init writes once and never owns. With apart, the facts hold what a
    # test helper's require mixes in, and the tests get a target of their
    # own that reads it (with_tests). Whether it changed what the checker
    # reads.
    # @rbs on: bool
    # @rbs apart: bool
    #: (bool, ?apart: bool) -> bool
    def checking_tests(on, apart: false)
      return false if on == @tests && apart == @apart

      before = @steepfile
      @tests = on
      @apart = apart
      @tests_unread = nil
      reading(@libraries)
      @steepfile != before
    end

    # Reads the app's db/ too, in the same target as the tests, as
    # config/sigfactory.rb's check_db says. Whether it changed what the
    # checker reads.
    # @rbs on: bool
    #: (bool) -> bool
    def checking_db(on)
      return false if on == @db

      before = @steepfile
      @db = on
      @tests_unread = nil
      reading(@libraries)
      @steepfile != before
    end

    # Reads the app's other Ruby too (Project#scripts), in the same target
    # as the tests, as config/sigfactory.rb's check_scripts says. Whether it
    # changed what the checker reads.
    # @rbs on: bool
    # @rbs config: bool
    # @rbs tasks: bool
    #: (bool, ?tasks: bool, ?config: bool) -> bool
    def checking_scripts(on, tasks: false, config: false)
      return false if on == @scripts && tasks == @tasks && config == @config_files

      before = @steepfile
      @tasks = tasks
      @scripts = on
      @config_files = config
      @tests_unread = nil
      reading(@libraries)
      @steepfile != before
    end

    # Reads the Steepfile with Steep's `implicitly_returns_nil!` in every
    # target, or as the app wrote it again. The rounds of types from bodies
    # read with the switch on: a call of a method whose signature RBS marks
    # `%a{implicitly-returns-nil}` (`Hash#[]`, `Array#first`, `Module#name`)
    # can return nil, and a type written from the value must say so. The
    # check reads the app's own setting, so what it reports is the app's.
    # @rbs on: bool
    #: (bool) -> void
    def returning_nil(on)
      return if on == !@unmarked.nil?

      if on
        @unmarked = @steepfile
        @steepfile = Steepfile.with_implicit_nil(@steepfile)
      else
        @steepfile = @unmarked || @steepfile
        @unmarked = nil
      end
      @steep = steep_of(@steepfile)
      @service = nil
      reread
    end

    # The checked files of the targets that read a call that can return
    # nil without nil, while the switch is on: a target the Steepfile's
    # text does not show under its name, as one made in a loop, does not
    # get it, and the types of its files cannot be written.
    # @rbs paths: Array[String]
    #: (Array[String]) -> Array[String]
    def without_nil(paths)
      return [] if @unmarked.nil?

      paths.select { |path| (target = @steep.target_for_source_path(Pathname(path))) && !target.implicitly_returns_nil }
    end

    # Of the libraries named, the ones some target reads the signatures of:
    # the Steepfile names it, reading added it, or the target's RBS
    # collection locks it.
    # @rbs names: Array[String]
    #: (Array[String]) -> Array[String]
    def read_libraries(names)
      read = @steep.targets.flat_map do |target|
        lock = target.options.load_collection_lock
        locked = lock.is_a?(RBS::Collection::Config::Lockfile) ? lock.gems.keys : [] #: Array[String]
        target.options.libraries.map { _1.split(":").first } + locked
      end
      names & read
    end

    # Names the classes and modules the signatures declare, so the checker
    # reads a def in a block that Ruby runs on one of them as that one's
    # (Implements). Until then it reads every file as it is.
    # self_of gives the self of the methods of such a block, and
    # instance_of the instance a callback block of a class or a concern
    # runs on.
    # @rbs known: ^(String) -> bool
    # @rbs self_of: ^(String) -> String?
    # @rbs instance_of: ^(String) -> String?
    #: (^(String) -> bool, ^(String) -> String?, ?^(String) -> String?) -> void
    def implementing(known, self_of, instance_of = ->(_) {})
      @known = known
      @self_of = self_of
      @instance_of = instance_of
    end

    # Names the lines where a def or a block that runs before its model's
    # row is written opens, by path, each with the type of that model's
    # record when it may not be saved. The checker then reads self there
    # as that record, so a column the row would hold can be nil.
    # @rbs notes: Hash[String, Hash[Integer, String]]
    #: (Hash[String, Hash[Integer, String]]) -> void
    def unsaved_at(notes)
      @unsaved_at = notes
    end

    # Names the lines of defs that read an instance variable only where it
    # holds a value, by path, each with the variable's name and its type
    # without nil (Guarded). The checker then reads it so in that def.
    # @rbs notes: Hash[String, Hash[Integer, [String, String]]]
    #: (Hash[String, Hash[Integer, [String, String]]]) -> void
    def held_at(notes)
      @held_at = notes
    end

    # Names the lines of defs that every way in reaches only after a
    # library's guard, by path, each with the type of self there: the
    # controller and the guard's interface, whose reader has no nil
    # (Guards). The checker then reads the reader so in that def.
    # @rbs notes: Hash[String, Hash[Integer, String]]
    #: (Hash[String, Hash[Integer, String]]) -> void
    def guarded_at(notes)
      @guarded_at = notes
    end

    # Hands the checker the app's templates, each read as a method body of
    # its view at a path of its own (Templates). Until then it reads none.
    # @rbs reads: Array[Templates::Read]
    #: (Array[Templates::Read]) -> void
    def templating(reads)
      @templates = reads.to_h { [_1.checked, _1] }
    end

    # Has the checker read each Rake file as the body of a method of
    # RakeFiles::MAIN, whose signature includes the modules Rake extends
    # main with, where on is true. Until then it reads them as they are.
    # @rbs on: bool
    #: (bool) -> void
    def raking(on)
      @raking = on
    end

    # The Rake files the checker reads as they are though raking is on,
    # each with the reason.
    #: () -> Hash[String, String]
    def rake_files_unwrapped
      return {} unless @raking

      checked_files.select { RakeFiles.file?(_1) }.filter_map do |path|
        _, reason = RakeFiles.wrap(File.read(File.join(@root, path), encoding: "UTF-8"))
        [path, reason] if reason
      end.to_h
    end

    # The text the checker reads for a Ruby file, a path from the root.
    # The notes about unsaved records go in first: Implements leaves a
    # line that has a note already.
    # @rbs path: String
    #: (String) -> String
    def source(path)
      template = @templates[path]
      return template.text if template

      text = File.read(File.join(@root, path), encoding: "UTF-8")
      return RakeFiles.wrap(text).first || text if @raking && RakeFiles.file?(path)
      return text unless path.end_with?(".rb")

      # sigfactory's own notes go in after, so they stay.
      text = Asserted.blank(text) if @plain_inference
      notes = @unsaved_at[path]
      text = Implements.noted(text, notes) if notes
      guarded = @guarded_at[path]
      text = Implements.noted(text, guarded) if guarded
      held = @held_at[path]
      text = Implements.held(text, held) if held
      Implements.annotate(text, @known, @self_of, @instance_of, path)
    end

    # The text with test/ and spec/ where check_tests is on, db/ where
    # check_db is on, and the app's other Ruby where check_scripts is on,
    # checked by the target that checks app/. A Steepfile with no such
    # target, with two, or whose text does not show its block under its
    # name gets none, with the reason: a guess could check them with the
    # signatures of another target.
    # @rbs text: String
    #: (String) -> String
    def with_tests(text)
      widened, reason = widen(text, tests: @tests, db: @db, scripts: @scripts)
      @tests_unread = reason
      widened
    end

    # The Steepfile a rename tool reads: the checker's, with every Ruby
    # file of the app that it does not read checked too, whatever the
    # switches say. A rename must see each call of a name, and a call the
    # checker cannot type only stops the rename there; the check reads the
    # extra files only where a switch turns them on, since their lines are
    # not all true yet.
    #: () -> String
    def steepfile_for_renames = widen(@steepfile, tests: true, db: true, scripts: true).first

    # The text with the given kinds of files checked by the target that
    # checks app/, and why it has none of them, if so. A folder the app
    # does not have, or a file a target checks already, is left out.
    # @rbs text: String
    # @rbs tests: bool
    # @rbs db: bool
    # @rbs scripts: bool
    #: (String, tests: bool, db: bool, scripts: bool) -> [String, String?]
    def widen(text, tests:, db:, scripts:)
      steep = steep_of(text)
      loader = Steep::Services::FileLoader.new(base_dir: Pathname(@root))
      checked = steep.targets.to_h do |target|
        [target.name.to_s, [*target.groups, target].flat_map { loader.each_path_in_patterns(_1.source_pattern).to_a }.select { target.possible_source_file?(_1) }.map(&:to_s)]
      end
      app = checked.select { |_, paths| paths.any? { _1.start_with?("app/") } }.keys
      return [text, app.empty? ? "no target of the Steepfile checks app/" : "targets #{app.join(" and ")} each check app/"] if app.size != 1
      return [text, "the Steepfile's text does not show the block of target #{app.first}, which checks app/"] unless Steepfile.shown(text).include?(app.first)

      wanted = [*(%w[test spec] if tests), *("db" if db)] #: Array[String]
      folders = wanted.select { |folder| File.directory?(File.join(@root, folder)) && checked.values.flatten.none? { _1.start_with?("#{folder}/") } }
      read = checked.values.flatten.to_set
      files = if scripts
                self.scripts
              else
                selected = @tasks ? self.scripts("lib/tasks/**/*.rake") : [] #: Array[String]
                selected.concat(self.scripts("config/**/*.rb").reject { _1 == "config/routes.rb" }) if @config_files
                selected
              end
      files = files.reject { read.include?(_1) }
      tests = folders & %w[test spec]
      return [Steepfile.with_checks(text, app.first, folders + files), nil] if tests.empty? || !@apart

      # What a test helper's require mixes in holds in the test process
      # only, so the tests get a target of their own, a copy of the one
      # that checks app/ that reads those signatures too, and app/ does
      # not see them. Each target loads the signatures on its own.
      target = steep.targets.find { _1.name.to_s == app.first } or return [text, nil]
      copied = Steepfile.with_copy(text, app.first, TESTS_TARGET, ignored: target.source_pattern.patterns, checks: tests, signatures: [TEST_SIGNATURES])
      [Steepfile.with_ignored_signatures(Steepfile.with_checks(copied, app.first, folders - tests + files), app.first, [TEST_SIGNATURES]), nil]
    end

    # Folders at the top that hold no Ruby of the app's own, or Ruby another
    # switch reads: the tests (check_tests), db/ (check_db), the signatures,
    # and what a tool writes or installs.
    NOT_SCRIPTS = %w[test spec db sig vendor node_modules tmp log storage coverage public].freeze #: Array[String]

    # Ruby files Bundler or sigfactory reads, not the app: checking them
    # would ask for their DSL, which no signature of the app declares.
    TOOL_FILES = %w[Gemfile config/sigfactory.rb].freeze #: Array[String]

    # The app's Ruby that none of app/, lib/, the tests, or db/ holds, as
    # paths from the root: config/ (the routes and the initializers), the
    # Rake tasks, the Rakefile, config.ru, a script under bin/ or script/
    # whose first line runs Ruby, and any other Ruby at the top. Each is a
    # path of its own, not a folder, because Steep reads only `.rb` in a
    # folder and a Rake task or a script has no such extension. A path a
    # glob would read as a pattern is left out, since the Steepfile names
    # patterns.
    # @rbs pattern: String
    #: (?String) -> Array[String]
    def scripts(pattern = "**/*")
      Dir.glob(pattern, base: @root).sort.select do |path|
        next false if NOT_SCRIPTS.include?(path.split("/").first) || TOOL_FILES.include?(path) || path.end_with?(".gemspec") || path.match?(/[*?\[\]{}\\]/)

        full = File.join(@root, path)
        next false unless File.file?(full)

        if path.end_with?(".rb", ".rake", ".ru") || File.basename(path) == "Rakefile"
          true
        elsif File.extname(path).empty? && path.start_with?("bin/", "script/")
          File.open(full, "rb") { _1.gets.to_s }.match?(/\A#!.*\bruby\b/)
        else
          false
        end
      end
    end

    # The target that checks test/ and spec/ where the test helpers' requires
    # mixed something in, and the signatures of what they mixed in, which
    # only that target reads.
    TESTS_TARGET = "sigfactory_tests" #: String
    TEST_SIGNATURES = "sig/sigfactory/#{Signatures::TESTS_PATH}" #: String

    # The project of the app at root, checked by scarp where its gem and
    # its binary are there, and by Steep anywhere else.
    # @rbs root: String
    #: (String) -> Project
    def self.open(root) = ScarpProject.available? ? ScarpProject.new(root) : new(root)

    # Every error and warning of the given files, paths from the root, or of
    # every file the Steepfile names, with the call each argument diagnostic
    # sits on. Code Steep did not check comes as an error whatever the
    # Steepfile says, because Steep reports it as a hint or not at all and a
    # run that hides it looks clean. With untyped, each call Steep could not
    # check because its receiver is untyped comes as a warning too.
    # @rbs paths: Array[String]
    # @rbs untyped: bool
    #: (?Array[String], ?untyped: bool) -> Array[[Diagnostic, (Call | Read)?]]
    def diagnostics(paths = [], untyped: false)
      changes = load
      found = [] #: Array[[Diagnostic, (Call | Read)?]]
      changes.keys.sort.each do |path|
        next unless paths.empty? || paths.include?(path.to_s)

        if path.extname == ".rbs"
          found.concat(signature_diagnostics(path))
        else
          found.concat(source_diagnostics(path, untyped: untyped))
        end
      end
      in_templates(found)
    end

    # Every Ruby file some target of the Steepfile type checks, by its path
    # from the root, found as Steep finds them: by the check patterns.
    #: () -> Array[String]
    def checked_files
      loader = Steep::Services::FileLoader.new(base_dir: Pathname(@root))
      found = @steep.targets.flat_map { |target| [*target.groups, target].flat_map { loader.each_path_in_patterns(_1.source_pattern).to_a } }
      found.select { |path| @steep.targets.any? { _1.possible_source_file?(path) } }.map(&:to_s).uniq.sort
    end

    # Whether some target of the Steepfile reads the signature file.
    # @rbs path: String
    #: (String) -> bool
    def reads?(path) = @steep.targets.any? { _1.possible_signature_file?(Pathname(path)) }

    # Whether the checker reads the app's templates, as `templating` hands them.
    #: () -> bool
    def reads_templates? = !@templates.empty?

    # The library signatures (core, the Steepfile's libraries, and the RBS
    # collection) of each target that reads the signature file, or of every
    # target when none does: what a signature written there can name. A
    # signature directory the Steepfile names outside sig/, such as one that
    # holds a dependency's signatures, is read as a library too: what it
    # declares is not the project's own claim, and a skeleton that declared
    # a constant again beside it would make the environment fail.
    # @rbs path: String
    #: (String) -> Array[RBS::EnvironmentLoader]
    def libraries(path)
      readers = @steep.targets.select { _1.possible_signature_file?(Pathname(path)) }
      external = external_signatures
      (readers.empty? ? @steep.targets : readers).map do |target|
        loader = target.new_env_loader
        external.fetch(target.name.to_s).each { loader.add(path: Pathname(@root).join(_1)) }
        loader
      end
    end

    # Enumerate files as the target does. Loading a whole prefix would
    # pick up the generated skeleton itself for signature ".".
    #: () -> Hash[String, Array[String]]
    def external_signatures
      loader = Steep::Services::FileLoader.new(base_dir: Pathname(@root))
      @steep.targets.to_h do |target|
        files = [*target.groups, target].flat_map { loader.each_path_in_patterns(_1.signature_pattern).to_a }
        paths = files.select { target.possible_signature_file?(_1) }.map(&:to_s).reject { _1.start_with?("sig/") }
        [target.name.to_s, paths.uniq.sort]
      end
    end

    #: () -> Array[String]
    def dependency_signatures = external_signatures.values.flatten.uniq.sort

    # What keeps Steep from reading the RBS collection a target uses, nil
    # when nothing does or no target uses one. Without the collection there
    # are no Rails signatures, and every model call is an error.
    #: () -> String?
    def missing_collection
      @steep.targets.each do |target|
        found = target.options.load_collection_lock(force: true)
        case found
        when nil, RBS::Collection::Config::Lockfile then next
        when Pathname then return "#{found.relative_path_from(@root)} is missing"
        when RBS::Collection::Config::CollectionNotAvailable then return "the RBS collection is not installed"
        else return "#{target.options.collection_lock_path.relative_path_from(@root)} does not parse"
        end
      end
      nil
    end

    # Every call, in the given files or in every file the Steepfile checks,
    # to a query method that only Active Record answers, with at least one
    # argument: a call with none names nothing sigfactory checks. Each comes
    # with what Steep knows of its receiver.
    # @rbs paths: Array[String]
    # @rbs roots: bool
    #: (?Array[String], ?roots: bool) -> Array[Query]
    def queries(paths = [], roots: false)
      load.keys.sort.flat_map do |path|
        next [] unless service.source_files.key?(path) && (paths.empty? || paths.include?(path.to_s))

        source_queries(path, roots:)
      end.map { in_template(_1) }
    end

    # The diagnostics with each one in a template at the template's place,
    # or at line 0 and saying so where the handler did not keep the line.
    # The method a template is read as and the code the handler writes for
    # itself are not the app's, so what the checker says of them is left out.
    # @rbs found: Array[[Diagnostic, (Call | Read)?]]
    #: (Array[[Diagnostic, (Call | Read)?]]) -> Array[[Diagnostic, (Call | Read)?]]
    def in_templates(found)
      found.filter_map do |diagnostic, call|
        template = @templates[diagnostic.path] or next [diagnostic, call]
        next if diagnostic.id == UNDECLARED_DEFINITION

        source = File.read(File.join(@root, template.path), encoding: "UTF-8")
        placed = in_template(diagnostic)
        case Templates.written(template, source, diagnostic.line, diagnostic.column)
        when :handler then next
        when :file then placed = placed.with(line: 0, message: "#{placed.message} #{Templates::MOVED}")
        end
        [placed, call]
      end
    end

    # A diagnostic or a query in a template at the template's own path and
    # place, so a line never names the text the checker read in its stead.
    #: (Diagnostic) -> Diagnostic
    #: (Query) -> Query
    def in_template(found)
      template = @templates[found.path] or return found
      line, column = Templates.place(template, found.line)
      found.with(path: template.path, line: line, column: column)
    end

    # Every def Steep type checked in the given files, or in every file the
    # Steepfile checks, with the type it gave the body and each return value.
    # Reuses the typing from an earlier check rather than checking again.
    # @rbs paths: Array[String]
    #: (?Array[String]) -> Array[Results::Result]
    def results(paths = [])
      checked_sources(paths).flat_map { source_results(_1) }
    end

    # The value of the block of each call with no receiver whose name is
    # among names, in the given files or in every file the Steepfile
    # checks, as a Result at the line the call opens on, with the call's
    # name as name and no owner: the caller says which method the block
    # becomes, as RSpec's let makes a method of its block. Reuses the
    # typing from an earlier check.
    # @rbs paths: Array[String]
    # @rbs names: Array[String]
    #: (Array[String], Array[String]) -> Array[Results::Result]
    def block_results(paths, names)
      checked_sources(paths).flat_map do |path|
        file = service.source_files.fetch(path)
        typing = file.typing
        root = file.node
        next [] unless typing && root

        parents = parents_of(root)
        found = [] #: Array[Results::Result]
        stack = [root] #: Array[untyped]
        until stack.empty?
          node = stack.pop
          next unless node.is_a?(::Parser::AST::Node)

          stack.concat(node.children.reverse)
          next unless node.type == :block

          call = node.children[0]
          next unless call.type == :send && call.children[0].nil? && names.include?(call.children[1].to_s)

          found << body_result(path.to_s, call.location.line, nil, call.children[1].to_s, false, node.children[2], typing, parents)
        end
        found
      end
    end

    # Every write to an instance variable Steep type checked in the given
    # files, or in every file the Steepfile checks, with the type of the
    # written value. Reuses the typing from an earlier check.
    # @rbs paths: Array[String]
    #: (?Array[String]) -> Array[Results::Assignment]
    def assignments(paths = [])
      checked_sources(paths).flat_map { source_assignments(_1) }
    end

    # Every write to a local variable Steep type checked in the given files,
    # or in every file the Steepfile checks, with the type of the written
    # value, untyped where an untyped part made it. Reassigned reads them to
    # say when the checker's type of a local holds past a write in a block
    # or a loop. Reuses the typing from an earlier check.
    # @rbs paths: Array[String]
    #: (?Array[String]) -> Array[Reassigned::LocalWrite]
    def local_writes(paths = [])
      checked_sources(paths).flat_map { source_local_writes(_1) }
    end

    # Every call Steep type checked in the given files, or in every file the
    # Steepfile checks, with the methods it reached and the type of each
    # argument. Reuses the typing from an earlier check.
    # @rbs paths: Array[String]
    #: (?Array[String]) -> Array[Parameters::Call]
    def calls(paths = [])
      checked_sources(paths).flat_map { source_calls(_1) }
    end

    # The files as the calls JSON of a rename tool reads them: each file's
    # path, whether the checker read it, and each call with where it is,
    # the declarations it reached, and the types of its receiver and its
    # value, and the file's diagnostics. A file the checker does not read
    # has the status unread. Unlike calls, it answers for templates too.
    # @rbs paths: Array[String]
    #: (Array[String]) -> Array[Hash[String, untyped]]
    def call_files(paths)
      load unless @loaded
      paths.map do |name|
        path = Pathname(name)
        target = service.source_files.key?(path) && @steep.target_for_source_path(path)
        next { "path" => name, "kind" => "ruby", "status" => "unread" } unless target

        typecheck(path, target) unless @checked.include?(path)
        typing = service.source_files.fetch(path).typing
        next { "path" => name, "kind" => "ruby", "status" => "error", "diagnostics" => [] } unless typing

        calls = typing.method_calls.map { |node, call| call_entry(node, call) }
                      .sort_by { [_1.dig("start", "line"), _1.dig("start", "column"), _1.dig("end", "line").to_i, _1.dig("end", "column").to_i] }
        diagnostics = typing.errors.map do |error|
          { "code" => error.diagnostic_code, "start" => { "line" => error.location&.line.to_i, "column" => error.location&.column.to_i },
            "message" => error.header_line }
        end
        { "path" => name, "kind" => "ruby", "status" => "typed", "calls" => calls, "diagnostics" => diagnostics }
      end
    end
    
    # Only the generated signatures can change between rounds. Every
    # source may use a changed type, so check all the sources again.
    # @rbs paths: Array[String]
    #: (Array[String]) -> void
    def reread_signatures(paths)
      return unless @loaded

      # A full load skips absent files. Start with a fresh service so
      # the declaration of a removed file cannot survive that load.
      if paths.any? { !File.file?(File.join(@root, _1)) }
        @service = nil
        reread
        return
      end

      changes = {} #: Hash[Pathname, Array[untyped]]
      paths.each do |file|
        path = Pathname(file)
        next unless reads?(file)

        changes[path] = [Steep::Services::ContentChange.string(source(file))]
      end
      service.update(changes: changes) unless changes.empty?
      @alias_builder = nil
      @checked.clear
    end

    # A project that answers results and assignments, reading the files
    # as this one does: this one.
    #: () -> Project
    def answering_results = self

    # Reads the files again before the next answer, as after sigfactory
    # wrote signatures: results and assignments reuse the last check
    # otherwise.
    #: () -> void
    def reread
      @loaded = false
      @checked.clear
    end

    # Reads the files as the other project does: the same Steepfile's text
    # with the libraries it added, the same notes, and the same templates.
    # @rbs other: Project
    #: (Project) -> self
    def read_as(other)
      @steepfile = other.steepfile_text
      @steep = steep_of(@steepfile)
      @added_libraries = other.added_libraries
      @known, @self_of, @instance_of = other.implemented
      @unsaved_at = other.unsaved_notes
      @held_at = other.held_notes
      @guarded_at = other.guarded_notes
      @templates = other.templates
      @service = nil
      reread
      self
    end

    # The Steepfile as the checker reads it, including the switches.
    #: () -> String
    def steepfile_text = @steepfile

    # Body inference in a plain project reads the text without the author's
    # type comments (Asserted): the checker takes each as given, and no run
    # has shown it. A check still reads them, and so does every answer
    # outside the rounds.
    #: (bool) -> void
    def plain_inference(on)
      return if @plain_inference == on

      @plain_inference = on
      @service = nil
      reread
    end

    protected

    #: () -> [^(String) -> bool, ^(String) -> String?, ^(String) -> String?]
    def implemented = [@known, @self_of, @instance_of]

    #: () -> Hash[String, Templates::Read]
    def templates = @templates

    #: () -> Hash[String, Hash[Integer, String]]
    def unsaved_notes = @unsaved_at

    #: () -> Hash[String, Hash[Integer, [String, String]]]
    def held_notes = @held_at

    #: () -> Hash[String, Hash[Integer, String]]
    def guarded_notes = @guarded_at

    private

    # The Steep project of a Steepfile's text. Untyped here: the signatures
    # sigfactory ships name nothing of Steep's.
    # @rbs text: String
    #: (String) -> untyped
    def steep_of(text)
      path = File.join(@root, "Steepfile")
      project = Steep::Project.new(steepfile_path: Pathname(path))
      Steep::Project::DSL.parse(project, text, filename: path)
      project
    end

    # Built on first use: it reads every signature of the Steepfile's
    # libraries, which a project that only answers about the Steepfile, or
    # one scarp checks, never needs.
    #: () -> untyped
    def service
      @service ||= Steep::Services::TypeCheckService.new(project: @steep)
    rescue RBS::DuplicatedDeclarationError => e
      raise LibraryConflict, conflict(e)
    end

    public

    # What keeps the libraries' signatures from loading together, as a
    # sentence, or nil. It loads them as Steep does, which takes seconds, so
    # it is asked only once a checker has failed.
    #: () -> String?
    def library_conflict
      @steep.targets.each do |target|
        RBS::Environment.from_loader(target.new_env_loader)
      rescue RBS::DuplicatedDeclarationError => e
        return conflict(e)
      end
      nil
    end

    # The arms of the result of each overload of a library's method, as
    # the signatures the checker reads declare it, for the rule that types
    # an override from its body (Results.fits?). nil where the checker does
    # not declare the method, or where a result names a type the arms
    # cannot hold: self, instance, class, a type parameter, an interface,
    # a tuple, a record, or a proc, whose meaning depends on the caller.
    # owner is the library's class or module, written from the top.
    # @rbs owner: String
    # @rbs name: String
    # @rbs singleton: bool
    #: (String, String, bool) -> Array[Array[String]]?
    def declared_bounds(owner, name, singleton)
      builder = alias_builder or return nil
      type_name = RBS::TypeName.parse(owner.start_with?("::") ? owner : "::#{owner}")
      definition = singleton ? builder.build_singleton(type_name) : builder.build_instance(type_name)
      method = definition.methods[name.to_sym] or return nil
      bounds = method.defs.map do |defined|
        method_type = defined.type
        return nil unless method_type.type_params.empty? && method_type.type.is_a?(::RBS::Types::Function)

        bound_arms(expanded_alias(method_type.type.return_type)) or return nil
      end
      bounds.empty? ? nil : bounds
    rescue StandardError
      nil
    end

    private

    # The arms of a declared result as Steep prints them, or nil where an
    # arm is not one Results.fits? can hold. void and top hold anything,
    # and a literal holds itself alone.
    # @rbs type: untyped
    #: (untyped) -> Array[String]?
    def bound_arms(type)
      case type
      when ::RBS::Types::Union
        arms = type.types.map { bound_arms(expanded_alias(_1)) }
        arms.all? ? arms.flat_map { _1 || [] }.uniq : nil
      when ::RBS::Types::Optional
        inner = bound_arms(expanded_alias(type.type)) or return nil
        (inner + ["nil"]).uniq
      when ::RBS::Types::Bases::Any, ::RBS::Types::Bases::Void, ::RBS::Types::Bases::Top then ["untyped"]
      when ::RBS::Types::Bases::Bool then ["bool"]
      when ::RBS::Types::Bases::Nil then ["nil"]
      when ::RBS::Types::Literal then [type.to_s]
      when ::RBS::Types::ClassInstance
        type.free_variables.empty? && !type.to_s.match?(/\b(?:self|instance|class)\b/) ? [type.to_s] : nil
      end
    end

    # @rbs error: RBS::DuplicatedDeclarationError
    #: (RBS::DuplicatedDeclarationError) -> String
    def conflict(error)
      places = error.decls.filter_map(&:location)
      owners = places.map { owner_of(_1.buffer.name.to_s) }.uniq
      gems = owners.filter_map { _1.delete_prefix("the gem ") if _1.start_with?("the gem ") }
      fix = gems.empty? ? "" : "; to leave #{gems.last}'s out, list it under gems: in rbs_collection.yaml with ignore: true and run rbs collection install"
      at = places.map { "#{_1.buffer.name}:#{_1.start_line}" }.join(", ")
      "#{owners.join(" and ")} both declare #{error.name} (#{at}), so the signatures cannot load#{fix}"
    end

    # Who wrote the signature file at a path: Ruby's own signatures, a gem
    # through the RBS collection or its own sig/, or the app.
    # @rbs path: String
    #: (String) -> String
    def owner_of(path)
      collected = path[%r{/\.gem_rbs_collection/([^/]+)/}, 1]
      return "the gem #{collected}" if collected

      spec = Gem::Specification.each.find { path.start_with?("#{_1.full_gem_path}/") }
      return "the app's signatures" unless spec
      return "Ruby's own signatures" if spec.name == "rbs"

      "the gem #{spec.name}"
    end

    # @rbs path: Pathname
    # @rbs roots: bool
    #: (Pathname, roots: bool) -> Array[Query]
    def source_queries(path, roots:)
      target = @steep.target_for_source_path(path) or return []
      typecheck(path, target)
      file = service.source_files.fetch(path)
      typing = file.typing
      root = file.node
      return [] unless typing && root

      parents = parents_of(root)
      context = ->(node) { context_at(path, target, file.content, node) } #: ^(untyped) -> untyped
      calls = [root, *parents.keys].select { roots ? %i[send csend].include?(_1.type) : query?(_1) }.sort_by do |call|
        location = call.location.selector || call.location.expression
        [location.line, location.column]
      end
      calls.filter_map { query_of(path, _1, typing, parents, context) }
    end

    # @rbs node: untyped
    #: (untyped) -> bool
    def query?(node)
      %i[send csend].include?(node.type) && Registry::QUERIES.include?(node.children[1].to_s) && node.children.size > 2
    end

    # @rbs path: Pathname
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs context: ^(untyped) -> untyped
    #: (Pathname, untyped, untyped, Hash[untyped, untyped], ^(untyped) -> untyped) -> Query?
    def query_of(path, node, typing, parents, context)
      receiver = typing.call_of(node: node).receiver_type.to_s
      receiver = context.call(node)&.self_type&.to_s || receiver if receiver == "self"
      subject = node.children[0]
      selector = node.location.selector || node.location.expression
      Query.new(
        path: path.to_s, line: selector.line, column: selector.column, method: node.children[1].to_s,
        receiver: receiver, text: subject ? one_line(subject) : "self",
        origin: receiver == "untyped" ? origin_of(subject, typing, parents, context) : nil
      )
    rescue Steep::Typing::UnknownNodeError
      nil
    end

    # Where an untyped receiver's type is lost. A call on an untyped
    # receiver is untyped too, so a chain of them is followed back to where
    # it starts.
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs context: ^(untyped) -> untyped
    #: (untyped, untyped, Hash[untyped, untyped], ^(untyped) -> untyped) -> Origin
    def origin_of(node, typing, parents, context)
      return Origin.new(kind: "self", name: "self", owner: nil, declared: nil, calls: []) unless node

      while (inner = receiver_node(node)) && untyped?(inner, typing)
        node = inner
      end
      case node.type
      when :ivar then instance_variable_origin(node, parents, context)
      when :lvar then block_origin(node, parents, typing) || local_origin(node, parents, context)
      when :send, :csend, :block, :numblock
        call = %i[block numblock].include?(node.type) ? node.children[0] : node
        Origin.new(kind: "call", name: call.children[1].to_s, owner: called_method(call, typing), declared: nil, calls: [])
      when :const then Origin.new(kind: "constant", name: one_line(node), owner: nil, declared: nil, calls: [])
      when :self then Origin.new(kind: "self", name: "self", owner: nil, declared: nil, calls: [])
      else Origin.new(kind: "expression", name: one_line(node), owner: nil, declared: nil, calls: [])
      end
    end

    # An instance variable has no declared type when Steep's environment
    # there holds none for it: what Steep itself reads it from.
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs context: ^(untyped) -> untyped
    #: (untyped, Hash[untyped, untyped], ^(untyped) -> untyped) -> Origin
    def instance_variable_origin(node, parents, context)
      name = node.children[0]
      found = context.call(node)
      declared = found && !found.type_env[name] ? [] : nil #: Array[String]?
      Origin.new(kind: "instance_variable", name: name.to_s, owner: found&.self_type&.to_s, declared: declared,
                 calls: instance_variable_calls(node, parents))
    end

    # A local variable is a parameter of its method when the method's
    # parameters name it, no block between them names it, and nothing in
    # the method assigns it: its value is then the one the method was
    # called with, of the type the method's signature gives it.
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs context: ^(untyped) -> untyped
    #: (untyped, Hash[untyped, untyped], ^(untyped) -> untyped) -> Origin
    def local_origin(node, parents, context)
      name = node.children[0]
      calls = local_calls(node, parents)
      return Origin.new(kind: "local_variable", name: name.to_s, owner: nil, declared: nil, calls: calls) unless parameter?(node, parents)

      found = context.call(node)
      method = found&.method_context
      owner = method && method_name(found.self_type, method.name)
      declared =
        if method.nil? then nil
        elsif method.method then method.method.defs.filter_map { _1.member.location&.buffer&.name&.to_s }
        elsif method.method_type.nil? then []
        end #: Array[String]?
      Origin.new(kind: "parameter", name: name.to_s, owner: owner, declared: declared, calls: calls)
    end

    # A parameter of a block holds what the method the block is passed to
    # yields, so its type is lost there: on the receiver, when the call's
    # receiver is untyped and the checker knows no method, or in the
    # method's own signature, which gives the block untyped. nil for any
    # other local, and for a block parameter that the block assigns.
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs typing: untyped
    #: (untyped, Hash[untyped, untyped], untyped) -> Origin?
    def block_origin(node, parents, typing)
      block = binding_block(node, parents) or return
      call = block.children[0]
      calls = local_calls(node, parents)
      name = node.children[0].to_s
      if (receiver = receiver_node(call)) && untyped?(receiver, typing)
        return Origin.new(kind: "untyped_receiver_block_parameter", name: name, owner: call.children[1].to_s, declared: nil, calls: calls)
      end

      # Steep keeps the call of a send with a block on the block node.
      owner = called_method(block, typing) || called_method(call, typing) or return

      Origin.new(kind: "block_parameter", name: name, owner: owner, declared: nil, calls: calls)
    end

    # The block whose parameters bind a local variable, when that is where
    # its value comes from: the block does not assign it.
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, Hash[untyped, untyped]) -> untyped
    def binding_block(node, parents)
      name = node.children[0]
      child = node
      scope = parents[node]
      until scope.nil? || LOCAL_SCOPES.include?(scope.type)
        if scope.type == :block && !scope.children[0].equal?(child) && parameter_names(scope.children[1]).include?(name)
          return assigns?(scope.children[2], name) ? nil : scope
        end
        child = scope
        scope = parents[scope]
      end
      nil
    end

    # What the code around a local variable calls on it, within the method

    # or the class or module body it lives in; a block shares the variables
    # of the scope around it. A variable bound there more than once, as a
    # reassigned parameter is, can hold two values, so it gets none.
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, Hash[untyped, untyped]) -> Array[String]
    def local_calls(node, parents)
      name = node.children[0]
      scope = node
      while (outer = parents[scope])
        scope = outer
        break if LOCAL_SCOPES.include?(scope.type)
      end
      nodes = within(scope)
      bound = nodes.count { BINDINGS.include?(_1.type) && _1.children[0] == name }
      bound > 1 ? [] : calls_on(nodes, :lvar, name)
    end

    # What the instance methods of a class or module, in this file, call on
    # one of its instance variables. One that two places assign can hold
    # two values, so it gets none, and so does one read outside an instance
    # method, which may be the class's own.
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, Hash[untyped, untyped]) -> Array[String]
    def instance_variable_calls(node, parents)
      name = node.children[0]
      method = parents[node]
      method = parents[method] until method.nil? || LOCAL_SCOPES.include?(method.type) || instance_method?(method)
      owner = method && instance_method?(method) ? parents[method] : nil #: untyped
      owner = parents[owner] until owner.nil? || LOCAL_SCOPES.include?(owner.type)
      return [] unless owner && %i[class module].include?(owner.type)

      nodes = within(owner).select { instance_method?(_1) }.flat_map { within(_1) }
      nodes.count { _1.type == :ivasgn && _1.children[0] == name } > 1 ? [] : calls_on(nodes, :ivar, name)
    end

    # Whether the node runs as an instance method: a def, or the block of
    # a test, setup, or teardown in a class body, which Rails runs on the
    # test, where setup is the usual place to assign what a test reads.
    # @rbs node: untyped
    #: (untyped) -> bool
    def instance_method?(node)
      return true if node.type == :def
      return false unless node.type == :block

      call = node.children[0]
      call.type == :send && call.children[0].nil? && Signatures::TEST_BLOCKS.key?(call.children[1].to_s)
    end

    # Every node of a scope, in the order written. A method, class, or
    # module inside it is listed and not entered: it has a scope of its own.
    # @rbs scope: untyped
    #: (untyped) -> Array[untyped]
    def within(scope)
      scope.children.flat_map do |child|
        next [] unless child.is_a?(::Parser::AST::Node)

        LOCAL_SCOPES.include?(child.type) ? [child] : [child, *within(child)]
      end
    end

    # The names of the methods called on the variable, each once.
    # @rbs nodes: Array[untyped]
    # @rbs type: Symbol
    # @rbs name: Symbol
    #: (Array[untyped], Symbol, Symbol) -> Array[String]
    def calls_on(nodes, type, name)
      found = nodes.filter_map do |node|
        next unless %i[send csend].include?(node.type)

        receiver = node.children[0]
        node.children[1].to_s if receiver.is_a?(::Parser::AST::Node) && receiver.type == type && receiver.children[0] == name
      end
      found.uniq
    end

    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, Hash[untyped, untyped]) -> bool
    def parameter?(node, parents)
      name = node.children[0]
      child = node
      scope = parents[node]
      until scope.nil?
        case scope.type
        when :block
          # A block's parameters cover its body, not the call it is passed to.
          return false if !scope.children[0].equal?(child) && parameter_names(scope.children[1]).include?(name)
        when :numblock
          return false if !scope.children[0].equal?(child) && name.to_s.match?(/\A_[1-9]\z/)
        when :def, :defs
          arguments = scope.type == :def ? scope.children[1] : scope.children[2]
          return parameter_names(arguments).include?(name) && !assigns?(scope, name)
        when :class, :module, :sclass
          return false
        end
        child = scope
        scope = parents[scope]
      end
      false
    end

    # @rbs node: untyped
    #: (untyped) -> Array[Symbol]
    def parameter_names(node)
      return [] unless node.is_a?(::Parser::AST::Node)

      own = PARAMETERS.include?(node.type) && node.children[0].is_a?(Symbol) ? [node.children[0]] : [] #: Array[Symbol]
      own + node.children.flat_map { parameter_names(_1) }
    end

    # @rbs node: untyped
    # @rbs name: Symbol
    #: (untyped, Symbol) -> bool
    def assigns?(node, name)
      return false unless node.is_a?(::Parser::AST::Node)
      return true if node.type == :lvasgn && node.children[0] == name

      node.children.any? { assigns?(_1, name) }
    end

    # The method Steep called, as it spells it, when it found one and the
    # arguments fit; nil otherwise.
    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> String?
    def called_method(node, typing)
      call = typing.call_of(node: node)
      return nil unless call.is_a?(Steep::TypeInference::MethodCall::Typed)

      names = call.method_decls.map { _1.method_name.to_s }.uniq
      names.size == 1 ? names.first : nil
    rescue Steep::Typing::UnknownNodeError
      nil
    end

    # @rbs self_type: untyped
    # @rbs name: Symbol
    #: (untyped, Symbol) -> String?
    def method_name(self_type, name)
      case self_type
      when Steep::AST::Types::Name::Singleton then "#{self_type.name}.#{name}"
      when Steep::AST::Types::Name::Instance then "#{self_type.name}##{name}"
      end
    end

    # The receiver a call or a block's call is sent to, nil for anything
    # else and for a call to self.
    # @rbs node: untyped
    #: (untyped) -> untyped
    def receiver_node(node)
      case node.type
      when :send, :csend then node.children[0]
      when :block, :numblock then receiver_node(node.children[0])
      end
    end

    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> bool
    def untyped?(node, typing)
      typing.type_of(node: node).to_s == "untyped"
    rescue Steep::Typing::UnknownNodeError
      false
    end

    # A compound assignment keeps the value on its parent. A target in
    # a parallel assignment has no value of its own in the syntax tree.
    #: (untyped, untyped) -> untyped
    def written_value(node, parent)
      return node if node.type == :op_asgn
      return node.children[1] if node.children[1]
      return unless parent && %i[or_asgn and_asgn].include?(parent.type)

      parent.children[1]
    end

    # Follow only inputs the checker marked untyped. The two checkers
    # store their evidence in different places: on the expression or on
    # the call that reads it. A missing answer proves nothing.
    # @rbs node: untyped
    # @rbs &unknown: (untyped, untyped, Integer?) -> bool
    #: (untyped) { (untyped, untyped, Integer?) -> bool } -> String?
    def unknown_write_input(node, &unknown)
      return unless node.is_a?(::Parser::AST::Node)

      loop do
        case node.type
        when :begin, :kwbegin
          node = node.children.last or return
        when :block, :numblock
          node = node.children.first
        when :send, :csend
          receiver, _, *arguments = node.children
          if receiver && unknown.call(receiver, node, nil)
            node = receiver
            next
          end
          index = arguments.each_index.find { unknown.call(arguments[_1], node, _1) }
          return one_line(node) unless index

          node = arguments[index]
        when :if, :and, :or
          parts = node.type == :if ? node.children.drop(1) : node.children
          part = parts.find { _1 && unknown.call(_1, nil, nil) }
          return one_line(node) unless part

          node = part
        else
          return one_line(node)
        end
      end
    end

    # Follow only positions that can supply the result. A condition or an
    # earlier statement can be untyped without making the result untyped.
    # Both checkers report the type of a call and of its receiver.
    # @rbs node: untyped
    # @rbs evidence: ^(untyped) -> [bool, bool]
    #: (untyped, ^(untyped) -> [bool, bool]) -> String?
    def unknown_input(node, evidence)
      return nil unless node.is_a?(::Parser::AST::Node)

      case node.type
      when :begin, :kwbegin, :when, :in_pattern, :resbody, :ivasgn, :lvasgn
        unknown_input(node.children.last, evidence)
      when :ensure
        unknown_input(node.children.first, evidence)
      when :if, :case, :case_match
        node.children.drop(1).each do |arm|
          input = unknown_input(arm, evidence)
          return input if input
        end
        nil
      when :and, :or, :rescue
        node.children.each do |part|
          input = unknown_input(part, evidence)
          return input if input
        end
        nil
      when :send, :csend, :block, :numblock, :itblock
        call = %i[send csend].include?(node.type) ? node : node.children.first
        return nil unless %i[send csend].include?(call.type)

        result, receiver = evidence.call(node)
        return nil unless result

        source = call.children.first
        if source && receiver
          unknown_input(source, evidence) || "receiver `#{one_line(source)}` on line #{source.location.line}"
        else
          "result of `#{call.children[1]}` on line #{call.location.line}"
        end
      end
    end

    # The source of the expression a method body ends with, on one line, or
    # nil when the body is empty.
    # @rbs node: untyped
    #: (untyped) -> String?
    def body_text_of(node)
      return nil unless node.is_a?(::Parser::AST::Node)

      whole = node
      node = node.children.last while node.is_a?(::Parser::AST::Node) && node.type == :begin && !node.children.empty?
      # Only a whole memo expression may justify a result in Results.
      return one_line(whole) if node&.type == :or_asgn && !whole.equal?(node)

      node.is_a?(::Parser::AST::Node) && node.location&.expression ? one_line(node) : nil
    end

    # Whether the value the body ends with, or a value it returns, is a
    # hash the code builds with its keys written out (built_hash?).
    # @rbs node: untyped
    #: (untyped) -> bool
    def ends_built?(node)
      return false unless node.is_a?(::Parser::AST::Node)

      built_hash?(node) || returned_values(node).any? { built_hash?(_1) }
    end

    # The values of the returns of a body, not of a def or lambda inside it.
    # @rbs node: untyped
    #: (untyped) -> Array[untyped]
    def returned_values(node)
      return [] unless node.is_a?(::Parser::AST::Node)
      return [] if LOCAL_SCOPES.include?(node.type) || lambda_block?(node)
      return [node.children[0]] if node.type == :return

      node.children.flat_map { returned_values(_1) }
    end

    # Whether a value is a hash literal, a merge or merge! onto a value, or
    # a value that ends with one of those (the last expression of a begin,
    # either branch of an if, the value of ||=). The checker widens the
    # keys of such a hash to Symbol, and Results then leaves it untyped.
    # @rbs node: untyped
    #: (untyped) -> bool
    def built_hash?(node)
      return false unless node.is_a?(::Parser::AST::Node)

      case node.type
      when :hash then true
      when :send, :csend then %i[merge merge!].include?(node.children[1])
      when :begin, :kwbegin then built_hash?(node.children.last)
      when :if then built_hash?(node.children[1]) || built_hash?(node.children[2])
      when :or_asgn, :and_asgn then built_hash?(node.children[1])
      else false
      end
    end

    # The source of a node on one line: a chain broken over lines joins up
    # again at its dots.
    # @rbs node: untyped
    #: (untyped) -> String
    def one_line(node) = node.location.expression.source.gsub(/\s*\n\s*(?=[.&])/, "").gsub(/\s*\n\s*/, " ")

    #: () -> Hash[Pathname, Array[untyped]]
    def load
      changes = {} #: Hash[Pathname, Array[untyped]]
      # A check pattern can name a script without a Ruby extension.
      # Let Steep find those files so its ignores still apply.
      (Dir.glob("**/*.{rb,rbs}", base: @root) | checked_files).each do |file|
        path = Pathname(file)
        next unless @steep.targets.any? { _1.possible_source_file?(path) || _1.possible_signature_file?(path) }

        changes[path] = [Steep::Services::ContentChange.string(source(file))]
      end
      @templates.each_key do |file|
        path = Pathname(file)
        next unless @steep.targets.any? { _1.possible_source_file?(path) }

        changes[path] = [Steep::Services::ContentChange.string(source(file))]
      end
      service.update(changes: changes)
      @loaded = true
      @alias_builder = nil
      @checked.clear
      changes
    end

    # Loads the project once and checks each selected Ruby file that has not
    # been checked since the last load, so results and assignments share one
    # pass with diagnostics or with each other.
    # @rbs paths: Array[String]
    #: (Array[String]) -> Array[Pathname]
    def checked_sources(paths)
      load unless @loaded
      service.source_files.keys.sort.select do |path|
        next false unless paths.empty? || paths.include?(path.to_s)
        # A template's method is no method of the app.
        next false if @templates.key?(path.to_s)

        unless @checked.include?(path)
          target = @steep.target_for_source_path(path) or next false
          typecheck(path, target)
        end
        true
      end
    end

    # @rbs path: Pathname
    #: (Pathname) -> Array[Results::Result]
    def source_results(path)
      file = service.source_files.fetch(path)
      typing = file.typing
      root = file.node
      return [] unless typing && root

      parents = parents_of(root)
      entries = [] #: Array[[Integer, Results::Result]]
      typing.source_index.method_index.each do |method_name, entry|
        entry.definitions.each do |node|
          body_node = node.type == :def ? node.children[2] : node.children[3]
          singleton = method_name.is_a?(Steep::SingletonMethodName) || node.type == :defs || in_sclass?(node, parents)
          entries << [
            node.location.expression.begin_pos,
            body_result(path.to_s, node.location.line, method_name.type_name.to_s, method_name.method_name.to_s, singleton, body_node, typing, parents)
          ]
        end
      end
      entries.sort_by(&:first).map(&:last)
    end

    # What the checker gave a body: the value it ends with, untyped where
    # part of it is unknown, with the input that made it so, and the values
    # it returns.
    # @rbs path: String
    # @rbs line: Integer
    # @rbs owner: String?
    # @rbs name: String
    # @rbs singleton: bool
    # @rbs body_node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (String, Integer, String?, String, bool, untyped, untyped, Hash[untyped, untyped]) -> Results::Result
    def body_result(path, line, owner, name, singleton, body_node, typing, parents)
      body = body_node ? body_type(body_node, typing, parents) : "nil"
      body = "::String" if body == "untyped" && string_index_write?(body_node)
      body = "untyped" if partial_result?(body_node, parents, ->(n, bottom) { bottom ? type_of(n, typing) == "bot" && !raising?(n, typing) : partial_call?(n, typing) }, ->(n) { untyped_value?(n, typing) })
      input = if body == "untyped"
                unknown_input(body_node, ->(part) {
                  call = %i[send csend].include?(part.type) ? part : part.children.first
                  [untyped_value?(part, typing), !!call.children.first && untyped_value?(call.children.first, typing)]
                })
              end
      Results::Result.new(
        path: path, line: line, owner: owner, name: name, singleton: singleton, body: body,
        body_text: body_text_of(body_node), input: input,
        returns: return_types_of(body_node, typing, parents),
        built: ends_built?(body_node)
      )
    end

    # The methods whose bot says the call never returns: Kernel#raise and
    # its alias fail raise in every case, so nothing after one runs and it
    # gives no value. Other bot calls, such as loop, can end and give one.
    RAISING = %w[::Kernel#raise ::Kernel#fail].freeze #: Array[String]

    # The kinds of call Steep's typing records, as Parameters names them.
    CALL_KINDS = {
      "Steep::TypeInference::MethodCall::Typed" => "typed",
      "Steep::TypeInference::MethodCall::Untyped" => "untyped",
      "Steep::TypeInference::MethodCall::NoMethodError" => "no_method",
      "Steep::TypeInference::MethodCall::Error" => "error"
    }.freeze #: Hash[String, String]

    # One call as the calls JSON writes it. Steep keeps a call with a
    # block on the block node, and its place spans the block.
    # @rbs node: untyped
    # @rbs call: untyped
    #: (untyped, untyped) -> Hash[String, untyped]
    def call_entry(node, call)
      kind = call.class.name.to_s == "Steep::TypeInference::MethodCall::Special" ? "typed" : CALL_KINDS.fetch(call.class.name.to_s, "unknown")
      range = node.location.expression
      entry = {
        "method_name" => call.method_name.to_s, "node" => node.type.to_s,
        "start" => { "line" => range.line, "column" => range.column }, "end" => { "line" => range.last_line, "column" => range.last_column },
        "kind" => kind, "receiver_type" => call.receiver_type.to_s, "return_type" => call.return_type.to_s
      } #: Hash[String, untyped]
      entry["method_decls"] = call.method_decls.map { _1.method_name.to_s }.uniq if kind == "typed"
      entry
    end

    # @rbs path: Pathname
    #: (Pathname) -> Array[Parameters::Call]
    def source_calls(path)
      file = service.source_files.fetch(path)
      typing = file.typing
      root = file.node
      return [] unless typing && root

      parents = parents_of(root)
      calls = [root, *parents.keys].select { %i[send csend].include?(_1.type) }
                           .sort_by { [_1.location.expression.begin_pos, _1.location.expression.end_pos] }
                           .map { call_site(path.to_s, _1, typing, parents) }
      hold_loop_arguments(calls, root, parents)
    end

    # A loop can lose the value of break before a private call sees it.
    # On a shared line, pool risks for the same selector and slot.
    # @rbs calls: Array[Parameters::Call]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Array[Parameters::Call], untyped, Hash[untyped, untyped]) -> Array[Parameters::Call]
    def hold_loop_arguments(calls, root, parents)
      nodes = [root, *parents.keys]
      return calls unless nodes.any? { %i[while until while_post until_post for break].include?(_1.type) }

      held = Set.new #: Set[[Integer, String, Integer]]
      nodes.each do |node|
        next unless %i[send csend].include?(node.type)
        node.children.drop(2).each_with_index do |arg, index|
          next unless arg && loop_source?(arg, parents)

          held << [node.location.line, node.children[1].to_s, arg.type == :kwargs ? -1 : index]
        end
      end
      calls.map do |call|
        args = call.arguments.each_with_index.map do |pair, index|
          held.include?([call.line, call.name, index]) ? [pair.first, "untyped"] : pair
        end #: Array[[String, String]]
        keys = held.include?([call.line, call.name, -1]) ? call.keywords.transform_values { "untyped" } : call.keywords
        call.with(arguments: args, keywords: keys)
      end
    end

    # The call as Parameters reads it. Steep records a call with a block on
    # the block, and a call it could not read as unknown.
    # @rbs path: String
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (String, untyped, untyped, Hash[untyped, untyped]) -> Parameters::Call
    def call_site(path, node, typing, parents)
      parent = parents[node]
      holder = parent && %i[block numblock itblock].include?(parent.type) && parent.children[0].equal?(node) ? parent : node
      call = begin
        typing.call_of(node: holder)
      rescue Steep::Typing::UnknownNodeError
        nil
      end
      kind = CALL_KINDS.fetch(call.class.name.to_s, "unknown")
      reached = kind == "typed" ? call.method_decls.map { _1.method_name.to_s }.uniq.sort : [] #: Array[String]
      receiver = node.children[0]
      arguments = [] #: Array[[String, String]]
      keywords = {} #: Hash[String, String]
      spread = nil #: String?
      node.children.drop(2).each do |argument|
        case argument.type
        when :kwargs
          argument.children.each do |pair|
            if pair.type == :pair && pair.children[0].type == :sym
              value = pair.children[1]
              keywords[pair.children[0].children[0].to_s] = read_from_lossy_hash?(value, typing, parents) ? "untyped" : type_of(value, typing)
            else
              spread ||= "a keyword splat"
            end
          end
        when :block_pass then nil
        when :splat then spread ||= "a splat"
        when :forwarded_args, :forwarded_restarg, :forwarded_kwrestarg then spread ||= "forwarded arguments"
        else
          type = read_from_lossy_hash?(argument, typing, parents) ? "untyped" : type_of(argument, typing)
          type = "::String" if type == "untyped" && node.type == :send && node.children.size == 3 && string_index_write?(argument)
          arguments << [argument.type.to_s, type]
        end
      end
      Parameters::Call.new(
        path: path, line: node.location.line, name: node.children[1].to_s, kind: kind,
        receiver: receiver&.type&.to_s, receiver_type: receiver && call.respond_to?(:receiver_type) ? call.receiver_type.to_s : nil,
        reached: reached, arguments: arguments, keywords: keywords, spread: spread
      )
    end

    # Whether a def sits directly inside a `class << self` scope. Steep's
    # source index records those defs as InstanceMethodName, so the scope
    # settles singleton.
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, Hash[untyped, untyped]) -> bool
    def in_sclass?(node, parents)
      parent = parents[node]
      until parent.nil?
        return parent.type == :sclass if LOCAL_SCOPES.include?(parent.type)

        parent = parents[parent]
      end
      false
    end

    # The type of each return value that returns from the def whose body is
    # node, in source order. A plain block returns from the enclosing def; a
    # lambda or a nested def returns from itself.
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, Hash[untyped, untyped]) -> Array[String]
    def return_types_of(node, typing, parents)
      return [] unless node.is_a?(::Parser::AST::Node)

      found = [] #: Array[String]
      collect_returns(node, typing, found, parents)
      found
    end

    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs found: Array[String]
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, Array[String], Hash[untyped, untyped]) -> void
    def collect_returns(node, typing, found, parents)
      return unless node.is_a?(::Parser::AST::Node)
      return if LOCAL_SCOPES.include?(node.type) || lambda_block?(node)

      if node.type == :return
        found << return_value_type(node, typing, parents)
        return
      end

      node.children.each { collect_returns(_1, typing, found, parents) }
    end

    # @rbs node: untyped
    #: (untyped) -> bool
    def lambda_block?(node)
      return false unless %i[block numblock itblock].include?(node.type)

      call = node.children[0]
      call.is_a?(::Parser::AST::Node) && (call.type == :lambda || (call.type == :send && call.children[0].nil? && call.children[1] == :lambda))
    end

    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, Hash[untyped, untyped]) -> String
    def return_value_type(node, typing, parents)
      case node.children.size
      when 0 then "nil"
      when 1 then value_type(node.children[0], typing, parents)
      else
        # `return a, b` returns one array: untyped when any of its values is.
        values = node.children.map { value_type(_1, typing, parents) }
        values.include?("untyped") ? "untyped" : "[#{values.join(", ")}]"
      end
    end

    # @rbs path: Pathname
    #: (Pathname) -> Array[Results::Assignment]
    def source_assignments(path)
      file = service.source_files.fetch(path)
      typing = file.typing
      root = file.node
      return [] unless typing && root

      const_owners = {} #: Hash[untyped, String]
      const_owners.compare_by_identity
      typing.source_index.constant_index.each do |name, entry|
        entry.definitions.each { const_owners[_1] = name.to_s }
      end

      def_owners = {} #: Hash[untyped, String]
      def_owners.compare_by_identity
      typing.source_index.method_index.each do |method_name, entry|
        entry.definitions.each { def_owners[_1] = method_name.type_name.to_s }
      end

      found = [] #: Array[Results::Assignment]
      collect_assignments(path.to_s, root, typing, parents_of(root), const_owners, def_owners, nil, nil, false, found)
      found
    end

    # @rbs path: String
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs const_owners: Hash[untyped, String]
    # @rbs def_owners: Hash[untyped, String]
    # @rbs owner: String?
    # @rbs within: String?
    # @rbs singleton: bool
    # @rbs found: Array[Results::Assignment]
    #: (String, untyped, untyped, Hash[untyped, untyped], Hash[untyped, String], Hash[untyped, String], String?, String?, bool, Array[Results::Assignment]) -> void
    def collect_assignments(path, node, typing, parents, const_owners, def_owners, owner, within, singleton, found)
      return unless node.is_a?(::Parser::AST::Node)

      case node.type
      when :class
        collect_assignments(path, node.children[2], typing, parents, const_owners, def_owners, const_owners[node.children[0]], nil, false, found)
      when :module
        collect_assignments(path, node.children[1], typing, parents, const_owners, def_owners, const_owners[node.children[0]], nil, false, found)
      when :sclass
        sclass_owner = node.children[0].is_a?(::Parser::AST::Node) && node.children[0].type == :self ? owner : nil
        collect_assignments(path, node.children[1], typing, parents, const_owners, def_owners, sclass_owner, nil, true, found)
      when :def
        method_owner = def_owners[node] || owner
        name = node.children[0].to_s
        collect_assignments(path, node.children[1], typing, parents, const_owners, def_owners, method_owner, name, singleton, found)
        collect_assignments(path, node.children[2], typing, parents, const_owners, def_owners, method_owner, name, singleton, found)
      when :defs
        receiver = node.children[0]
        method_owner = def_owners[node] || (receiver.is_a?(::Parser::AST::Node) && receiver.type == :self ? owner : nil)
        name = node.children[1].to_s
        collect_assignments(path, node.children[2], typing, parents, const_owners, def_owners, method_owner, name, true, found)
        collect_assignments(path, node.children[3], typing, parents, const_owners, def_owners, method_owner, name, true, found)
      when :op_asgn
        lhs = node.children[0]
        if lhs.is_a?(::Parser::AST::Node) && lhs.type == :ivasgn
          # Steep attaches the written type of `@x += v` to the op_asgn node,
          # not to its lhs ivasgn node.
          record_assignment(path, node, lhs.children[0].to_s, typing, parents, owner, within, singleton, found)
          collect_assignments(path, node.children[2], typing, parents, const_owners, def_owners, owner, within, singleton, found)
        else
          node.children.each { collect_assignments(path, _1, typing, parents, const_owners, def_owners, owner, within, singleton, found) }
        end
      when :or_asgn, :and_asgn
        lhs = node.children[0]
        if lhs.is_a?(::Parser::AST::Node) && lhs.type == :ivasgn
          record_assignment(path, lhs, lhs.children[0].to_s, typing, parents, owner, within, singleton, found, built: built_hash?(node.children[1]))
          collect_assignments(path, node.children[1], typing, parents, const_owners, def_owners, owner, within, singleton, found)
        else
          node.children.each { collect_assignments(path, _1, typing, parents, const_owners, def_owners, owner, within, singleton, found) }
        end
      when :ivasgn
        record_assignment(path, node, node.children[0].to_s, typing, parents, owner, within, singleton, found)
        collect_assignments(path, node.children[1], typing, parents, const_owners, def_owners, owner, within, singleton, found)
      else
        node.children.each { collect_assignments(path, _1, typing, parents, const_owners, def_owners, owner, within, singleton, found) }
      end
    end

    # @rbs path: String
    # @rbs node: untyped
    # @rbs name: String
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs owner: String?
    # @rbs within: String?
    # @rbs singleton: bool
    # @rbs found: Array[Results::Assignment]
    # @rbs built: bool
    #: (String, untyped, String, untyped, Hash[untyped, untyped], String?, String?, bool, Array[Results::Assignment], ?built: bool) -> void
    def record_assignment(path, node, name, typing, parents, owner, within, singleton, found, built: built_hash?(node.children[1]))
      value = node.type == :ivasgn ? written_value(node, parents[node]) : node.children[1]
      type = overload_by_untyped?(node, typing) || untyped_part?(value, typing, parents) ? "untyped" : typing.type_of(node: node).to_s
      type = "untyped" if node.type == :ivasgn && loop_source?(value, parents)
      if node.type == :ivasgn && !node.children[1] && value
        type = "untyped" if overload_by_untyped?(value, typing) || partial_exit?(value, ->(n) { partial_call?(n, typing) })
      end
      # Outside a def, self is the class or module itself.
      input = nil #: String?
      if type == "untyped"
        rhs = written_value(node, parents[node])
        input = unknown_write_input(rhs) { |part, _, _| untyped?(part, typing) }
      end
      found << Results::Assignment.new(path: path, line: node.location.line, owner: owner, name: name, type: type, within: within, singleton: within.nil? || singleton, built: built, input: input)
    rescue Steep::Typing::UnknownNodeError
      nil
    end

    # @rbs path: Pathname
    #: (Pathname) -> Array[Reassigned::LocalWrite]
    def source_local_writes(path)
      file = service.source_files.fetch(path)
      typing = file.typing
      root = file.node
      return [] unless typing && root

      parents = parents_of(root)
      found = [] #: Array[Reassigned::LocalWrite]
      queue = [root] #: Array[untyped]
      while (node = queue.pop)
        next unless node.is_a?(::Parser::AST::Node)

        queue.concat(node.children.grep(::Parser::AST::Node))
        # Steep attaches the written type of `x += v` to the op_asgn node,
        # as with an instance variable. `x ||= v` and a target of a multiple
        # assignment give no entry, and the local stays as Reassigned left it.
        name, value = case node.type
                      when :lvasgn then [node.children[0], node.children[1]]
                      when :op_asgn
                        target = node.children[0]
                        [target.children[0], node.children[2]] if target.is_a?(::Parser::AST::Node) && target.type == :lvasgn
                      end
        next unless name && value

        begin
          given = typing.type_of(node: node).to_s
          type = overload_by_untyped?(node, typing) || untyped_part?(value, typing, parents) ? "untyped" : given
        rescue Steep::Typing::UnknownNodeError
          next
        end
        place = node.location.expression
        found << Reassigned::LocalWrite.new(path: path.to_s, line: place.line, column: place.column, name: name.to_s, type: type, loose: type != given)
      end
      found
    end

    # @rbs path: Pathname
    #: (Pathname) -> Array[[Diagnostic, (Call | Read)?]]
    def signature_diagnostics(path)
      found = [] #: Array[[Diagnostic, (Call | Read)?]]
      @steep.targets.each do |target|
        next unless target.possible_signature_file?(path)

        service.validate_signature(path: path, target: target)
        diagnostics = service.signature_validation_diagnostics.fetch(target.name)[path] or next
        diagnostics.each do |diagnostic|
          location = diagnostic.location
          found << [build(path, location.start_line, location.start_column, "error", diagnostic), nil]
        end
      end
      found
    end

    # @rbs path: Pathname
    # @rbs untyped: bool
    #: (Pathname, untyped: bool) -> Array[[Diagnostic, (Call | Read)?]]
    def source_diagnostics(path, untyped:)
      target = @steep.target_for_source_path(path) or return []
      diagnostics = typecheck(path, target) || []
      file = service.source_files.fetch(path)
      typing = file.typing
      return [[not_checked_file(path, diagnostics), nil]] unless typing
    
      parents = parents_of(file.node)
      formatter = Steep::Diagnostic::LSPFormatter.new(target.code_diagnostics_config)
      found = diagnostics.filter_map do |diagnostic|
        line, column = start_of(diagnostic.location)
        next [not_checked(path, line, column, "Steep stopped on this code, so it is not checked: #{diagnostic.header_line}"), nil] if diagnostic.diagnostic_code == UNEXPECTED
    
        severity = SEVERITIES[formatter.severity_for(diagnostic)] or next
        self_type = ->(node) { context_at(path, target, file.content, node)&.self_type&.to_s } #: ^(untyped) -> String?
        row = build(path, line, column, severity, diagnostic)
        if row.id == NO_METHOD
          row = row.with(nil_read: NilReads.key(diagnostic.node, diagnostic.type.to_s, parents))
        end
        [row, call_of(diagnostic, typing, parents, self_type) || read_of(diagnostic, typing)]
      end
      found.concat(untyped_calls(path, typing).map { [_1, nil] }) if untyped
      found
    end
    
    # A file Steep has no typing for: it did not parse, or Steep raised on it
    # and checked none of it.
    # @rbs path: Pathname
    # @rbs diagnostics: Array[untyped]
    #: (Pathname, Array[untyped]) -> Diagnostic
    def not_checked_file(path, diagnostics)
      syntax = diagnostics.find { _1.diagnostic_code == SYNTAX }
      if syntax
        line, column = start_of(syntax.location)
        return not_checked(path, line, column, "Steep cannot parse this file, so none of it is checked: #{syntax.header_line}")
      end

      not_checked(path, 1, 0, "Steep stopped on this file, so none of it is checked")
    end

    # Checks the file, and keeps what Steep raised on it, if anything.
    # @rbs path: Pathname
    # @rbs target: untyped
    #: (Pathname, untyped) -> untyped
    def typecheck(path, target)
      errors = [] #: Array[Exception]
      diagnostics = SteepErrors.collect(errors) { service.typecheck_source(path: path, target: target) }
      @checked << path
      if errors.empty?
        @failed.delete(path.to_s)
      else
        @failed[path.to_s] = Project.raised(errors.fetch(0))
      end
      diagnostics
    end

    # What Steep raised and the method it raised in, as a clause.
    # @rbs error: Exception
    #: (Exception) -> String
    def self.raised(error)
      # A block's label says so in front of its method's name.
      where = error.backtrace_locations&.first&.label&.sub(/\A(?:block (?:\(\d+ levels\) )?in )+/, "")
      where ? "Steep raised #{error.class} in #{where}" : "Steep raised #{error.class}"
    end
    
    # @rbs path: Pathname
    # @rbs line: Integer
    # @rbs column: Integer
    # @rbs message: String
    #: (Pathname, Integer, Integer, String) -> Diagnostic
    def not_checked(path, line, column, message)
      Diagnostic.new(
        path: path.to_s, line: line, column: column, severity: "error", id: NOT_CHECKED, message: message,
        model: nil, kind: "not_checked", name: nil, suggestion: nil, nil_read: nil
      )
    end
    
    # Each call whose receiver Steep types as untyped, so it checks neither
    # the method nor its arguments. The message names the method, so the
    # shelf counts the calls of each method apart.
    # @rbs path: Pathname
    # @rbs typing: untyped
    #: (Pathname, untyped) -> Array[Diagnostic]
    def untyped_calls(path, typing)
      calls = typing.method_calls.each_value.grep(Steep::TypeInference::MethodCall::Untyped)
      # Parser nodes are equal by shape, so two calls written the same way are
      # two calls only by identity.
      calls = calls.uniq { _1.node.__id__ }
      calls.map do |call|
        node = %i[block numblock itblock].include?(call.node.type) ? call.node.children[0] : call.node
        at = node.location.respond_to?(:selector) && node.location.selector || node.location.expression
        Diagnostic.new(
          path: path.to_s, line: at.line, column: at.column, severity: "warning", id: UNTYPED_CALL,
          message: "Steep cannot check the call to `#{call.method_name}`: its receiver is untyped",
          model: nil, kind: nil, name: nil, suggestion: nil, nil_read: nil
        )
      end.sort_by { [_1.line, _1.column] }
    end

    # @rbs location: untyped
    #: (untyped) -> [Integer, Integer]
    def start_of(location)
      location.is_a?(RBS::Location) ? [location.start_line, location.start_column] : [location.first_line, location.column]
    end

    # @rbs path: Pathname
    # @rbs line: Integer
    # @rbs column: Integer
    # @rbs severity: String
    # @rbs diagnostic: untyped
    #: (Pathname, Integer, Integer, String, untyped) -> Diagnostic
    def build(path, line, column, severity, diagnostic)
      Diagnostic.new(
        path: path.to_s, line: line, column: column, severity: severity,
        id: diagnostic.diagnostic_code, message: diagnostic.header_line,
        model: nil, kind: nil, name: nil, suggestion: nil, nil_read: nil
      )
    end

    # The read a refused call sits on, when its receiver is a call with no
    # argument, which a reader is: in `title.strip`, the read of title.
    # @rbs diagnostic: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> Read?
    def read_of(diagnostic, typing)
      return nil unless diagnostic.diagnostic_code == NO_METHOD

      node = diagnostic.node
      return nil unless %i[send csend].include?(node.type)

      reader = node.children[0]
      return nil unless reader && reader.type == :send && reader.children.size == 2

      on = reader.children[0]
      receiver = on.nil? || on.type == :self ? nil : typing.type_of(node: on).to_s
      Read.new(reader: reader.children[1].to_s, receiver: receiver, value: diagnostic.type.to_s, method: diagnostic.method.to_s)
    rescue Steep::Typing::UnknownNodeError
      nil
    end

    # The registry call an argument diagnostic is about: the call itself,
    # or the call whose argument, keyword, or value the diagnostic names.
    # @rbs diagnostic: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs self_type: ^(untyped) -> String?
    #: (untyped, untyped, Hash[untyped, untyped], ^(untyped) -> String?) -> Call?
    def call_of(diagnostic, typing, parents, self_type)
      return nil unless ARGUMENT_DIAGNOSTICS.include?(diagnostic.diagnostic_code)

      node = diagnostic.node
      until node.nil? || call?(node)
        parent = parents[node]
        return nil unless parent && (ARGUMENT_PARTS.include?(parent.type) || call?(parent))
        return nil if call?(parent) && parent.children[0].equal?(node)

        node = parent
      end
      node && call(node, typing, self_type)
    end

    # @rbs node: untyped
    #: (untyped) -> bool
    def call?(node)
      %i[send csend].include?(node.type) && Registry::BY_NAME.key?(node.children[1].to_s)
    end

    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs self_type: ^(untyped) -> String?
    #: (untyped, untyped, ^(untyped) -> String?) -> Call?
    def call(node, typing, self_type)
      receiver = typing.call_of(node: node).receiver_type.to_s
      # A call with no receiver reports its receiver as `self`. What self is
      # there, such as the relation a scoped association's lambda runs on,
      # is known only to the context Steep built at that place.
      receiver = self_type.call(node) || receiver if receiver == "self"
      arguments = node.children.drop(2).flat_map { arguments_of(_1, typing) }
      Call.new(method: node.children[1].to_s, receiver: receiver, arguments: arguments)
    rescue Steep::Typing::UnknownNodeError
      nil
    end

    # What Steep knows at a node: the type of self, the types of the
    # variables, and the method around it. Steep keeps the context of one
    # place only, the cursor it is given, so the file is checked again with
    # the cursor on the node.
    # @rbs path: Pathname
    # @rbs target: untyped
    # @rbs content: String
    # @rbs node: untyped
    #: (Pathname, untyped, String, untyped) -> untyped
    def context_at(path, target, content, node)
      signatures = service.signature_services.fetch(target.name)
      subtyping = signatures.current_subtyping or return nil
      source = Steep::Source.parse(content, path: path, factory: subtyping.factory)
      typing = Steep::Services::TypeCheckService.type_check(
        source: source, subtyping: subtyping, constant_resolver: signatures.latest_constant_resolver,
        cursor: node.location.expression.begin_pos
      )
      typing.cursor_context.context
    end

    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> Array[Argument]
    def arguments_of(node, typing)
      case node.type
      when :sym
        [Argument.new(keyword: nil, symbol: node.children[0].to_s, type: "::Symbol", at: place(node), value_at: place(node))]
      when :kwargs, :hash
        node.children.filter_map do |pair|
          next unless pair.type == :pair && pair.children[0].type == :sym

          key, value = pair.children
          Argument.new(keyword: key.children[0].to_s, symbol: nil, type: type_of(value, typing), at: place(key), value_at: place(value))
        end
      else
        [Argument.new(keyword: nil, symbol: nil, type: type_of(node, typing), at: place(node), value_at: place(node))]
      end
    end

    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> String
    def type_of(node, typing)
      typing.type_of(node: node).to_s
    rescue Steep::Typing::UnknownNodeError
      "untyped"
    end

    # Whether the checker reached only Kernel#raise or fail with the call
    # (RAISING), which never returns.
    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> bool
    def raising?(node, typing)
      return false unless %i[send csend].include?(node.type)

      call = typing.call_of(node: node)
      decls = call.respond_to?(:method_decls) ? call.method_decls.map { _1.method_name.to_s }.uniq : [] #: Array[String]
      !decls.empty? && decls.all? { RAISING.include?(_1) }
    rescue Steep::Typing::UnknownNodeError
      false
    end

    # Start at each exit and follow only local reads supplying its value.
    # Pool writes across branches and shadowing. Rebinding can cost precision,
    # but a later write must not clear a risk on another path.
    # @rbs body: untyped
    # @rbs check: ^(untyped, bool) -> bool
    # @rbs parents: Hash[untyped, untyped]
    # @rbs untyped: ^(untyped) -> bool -- whether the checker typed a call untyped
    #: (untyped, Hash[untyped, untyped], ^(untyped, bool) -> bool, ?^(untyped) -> bool) -> bool
    def partial_result?(body, parents, check, untyped = ->(_) { false })
      return false unless body

      writes = {} #: Hash[Symbol, Array[untyped]]
      pending = [body] #: Array[untyped]
      has_loop = false
      stack = [[body, true]] #: Array[[untyped, bool]]
      until stack.empty?
        node, outer = stack.pop
        next unless node.is_a?(::Parser::AST::Node)
        next if LOCAL_SCOPES.include?(node.type)

        has_loop = true if %i[while until while_post until_post for break].include?(node.type)
        # A call typed bot can hide the rest of a sequence (for example
        # loop can finish on StopIteration). A later expression may run.
        if outer && %i[send csend block numblock itblock].include?(node.type) && check.call(node, true)
          return true
        end
        pending << node if outer && node.type == :return
        if %i[or_asgn and_asgn].include?(node.type) && %i[lvasgn ivasgn gvasgn].include?(node.children.first.type)
          (writes[node.children.first.children.first] ||= []) << node
        elsif node.type == :lvasgn && node.children[1]
          (writes[node.children.first] ||= []) << node
        end
        # Captured writes can escape a lambda. Its returns cannot.
        outer = false if lambda_block?(node)
        node.children.each { |child| stack << [child, !!outer] }
      end
      # Even a typed call can carry a missing break value through its
      # receiver or an argument. Follow only dependencies of exits.
      return true if has_loop && pending.any? { loop_source?(_1, parents) }

      # At a final direct read, a preceding unconditional assignment
      # replaces older values. Keep every nested or later write. Restrict
      # this to literal replacements so the RHS cannot need the old value.
      if body.type == :begin && body.children.last.type == :lvar
        name = body.children.last.children.first
        replacement = body.children.reverse.find do |stmt|
          stmt.type == :lvasgn && stmt.children.first == name &&
            %i[int str sym nil true false].include?(stmt.children[1]&.type)
        end
        if replacement && pending.one?
          earlier = body.children.take_while { !_1.equal?(replacement) }
          known = writes[name] || []
          if known.all? { |w| w.equal?(replacement) || earlier.any? { _1.equal?(w) } }
            writes[name] = [replacement]
          end
        end
      end
      # Every member a call the checker typed untyped joins to an untyped
      # element, so such a literal leaves nothing out, as `[val[0]]`. Any
      # join around it drops it again: `c ? [u] : [1]` is
      # `::Array[::Integer]`. So only a literal that is the one exit itself,
      # through statements alone, or the one write of a local read once,
      # there, is open.
      opened = open_literals(body, pending, untyped)
      open = ->(node) { opened.any? { _1.equal?(node) } }
      follow = ->(part) {
        pending.concat(writes.delete(part.children.first) || []) if %i[lvar ivar gvar].include?(part.type)
        check.call(part, false)
      }
      until pending.empty?
        return true if partial_exit?(pending.pop, follow, false, open)
      end
      false
    end

    # @rbs body: untyped
    # @rbs pending: Array[untyped]
    # @rbs untyped: ^(untyped) -> bool
    #: (untyped, Array[untyped], ^(untyped) -> bool) -> Array[untyped]
    def open_literals(body, pending, untyped)
      return [] unless pending.one?

      tail = body
      tail = tail.children.last while tail.is_a?(::Parser::AST::Node) && %i[begin kwbegin].include?(tail.type)
      return [] unless tail.is_a?(::Parser::AST::Node)

      if tail.type == :lvar
        # One write, a statement of the body itself, and one read: no
        # branch, loop, or other write joins anything into the local.
        name = tail.children.first
        nodes = [body] #: Array[untyped]
        reads = 0
        written = [] #: Array[untyped]
        nodes.each do |node|
          next unless node.is_a?(::Parser::AST::Node)

          reads += 1 if node.type == :lvar && node.children.first == name
          written << node if node.type == :lvasgn && node.children.first == name
          nodes.concat(node.children)
        end
        write = written.first
        return [] unless written.one? && reads == 1 && body.type == :begin && body.children.any? { _1.equal?(write) }

        tail = write.children[1]
      end
      return [] unless tail.is_a?(::Parser::AST::Node) && tail.type == :array && !tail.children.empty?
      return [] unless tail.children.all? { %i[send csend].include?(_1.type) && untyped.call(_1) }

      [tail]
    end

    # Follow only values that can supply a write. A captured local may
    # refer to any of its writes, including ones in a sibling block.
    # @rbs value: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, Hash[untyped, untyped]) -> bool
    def loop_source?(value, parents)
      pending = [value] #: Array[untyped]
      seen = Set.new #: Set[Symbol]
      locals = [] #: Array[untyped]
      indexed = false
      until pending.empty?
        part = pending.pop
        next unless part.is_a?(::Parser::AST::Node)

        parts = part.children
        case part.type
        when :while, :until, :while_post, :until_post, :for
          return true if partial_exit?(part, ->(_) { false })
        when :lvar
          next unless seen.add?(parts.first)

          unless indexed
            indexed = true
            scope = part
            scope = parents[scope] while parents[scope] && !LOCAL_SCOPES.include?(scope.type)
            locals = [scope, *within(scope)].select { _1.type == :lvasgn }
          end
          locals.each do |write|
            pending << written_value(write, parents[write]) if write.children.first == parts.first
          end
        when :if, :case, :case_match then pending.concat(parts.drop(1))
        when :when, :in_pattern, :begin, :kwbegin then pending << parts.last
        when :ensure then pending << parts.first
        when :resbody then pending << parts[2]
        when :ivasgn, :lvasgn, :gvasgn then pending << parts[1]
        when :send, :csend, :return, :hash, :kwargs, :pair, :kwsplat, :block_pass, :super
          pending.concat(parts)
        when :block, :numblock, :itblock
          return true if escaping_break?([parts.last], true)

          pending << parts.first << parts.last
        when :or, :and, :rescue, :or_asgn, :and_asgn, :array, :splat then pending.concat(parts)
        end
      end
      false
    end

    # A bare break supplies nil even when the call normally returns self.
    # Nested blocks and loops establish their own jump targets.
    #: (Array[untyped], bool) -> bool
    def escaping_break?(pending, bare)
      until pending.empty?
        part = pending.pop
        next unless part.is_a?(::Parser::AST::Node)
        next if LOCAL_SCOPES.include?(part.type)
        return true if part.type == :break && (bare || !part.children.empty?)

        case part.type
        when :block, :numblock, :itblock
          # The call is evaluated outside the block's break target.
          pending << part.children.first
        when :while, :until, :while_post, :until_post
          next
        when :for
          pending << part.children[1]
        else
          pending.concat(part.children)
        end
      end
      false
    end

    # A reported result can omit a refused call, a bottom call which
    # returns by break, or a member of a literal. Walk value positions,
    # not predicates or discarded statements.
    # @rbs node: untyped
    # @rbs check: ^(untyped) -> bool
    # @rbs member: bool
    # @rbs open: ^(untyped) -> bool -- whether an array literal leaves nothing out
    #: (untyped, ^(untyped) -> bool, ?bool, ?^(untyped) -> bool) -> bool
    def partial_exit?(node, check, member = false, open = ->(_) { false })
      return false unless node.is_a?(::Parser::AST::Node)

      parts = node.children
      case node.type
      when :lvar, :ivar, :gvar then return check.call(node) && member
      when :while, :until, :while_post, :until_post, :for
        # A value carried by break can be missing from the loop type.
        # Hold this exit only when the loop supplies its value.
        return escaping_break?(parts.dup, false)
      when :sclass then return true
      when :if, :case, :case_match then parts = parts.drop(1)
      when :when, :in_pattern, :begin, :kwbegin then parts = [parts.last]
      when :ensure then parts = [parts.first]
      when :resbody then parts = [parts[2]]
      when :or_asgn, :and_asgn
        # The checker reports the write alone. Short circuiting can
        # return the value before the write instead.
        return true
      when :lvasgn
        return true if check.call(node)
        parts = [parts[1]]
      when :ivasgn, :gvasgn then parts = [parts[1]]
      when :array
        # A literal partial_result? found open leaves nothing out.
        return false if open.call(node)

        member = true
      when :splat then member = true
      when :or, :and, :rescue, :return then nil
      when :block, :numblock, :itblock
        return true if check.call(node)
        # A fold can return the initial accumulator or a later block value.
        # A generic instantiation from the initial argument alone misses
        # a block result which the checker has left unknown.
        call = parts.first
        return false unless %i[send csend].include?(call.type) && %i[inject reduce].include?(call.children[1])

        parts = [parts.last]
        member = true
      when :send, :csend then return check.call(node)
      else return member && node.type == :cvar && check.call(node)
      end
      parts.any? { partial_exit?(_1, check, member, open) }
    end

    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> bool
    def partial_call?(node, typing)
      if node.type == :lvasgn
        rhs = node.children[1]
        return !!rhs && !untyped_value?(rhs, typing) && untyped_part?(rhs, typing)
      end
      return true if %w[bot untyped].include?(type_of(node, typing))
      return false unless %i[send csend block numblock itblock].include?(node.type)

      call = typing.call_of(node: node)
      %w[error no_method untyped].include?(CALL_KINDS.fetch(call.class.name, "unknown"))
    rescue Steep::Typing::UnknownNodeError
      true
    end

    # The type Steep gives the value of a body. Steep types `@x ||= value`
    # on the write it makes, and leaves the whole expression without a type.
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, Hash[untyped, untyped]) -> String
    def body_type(node, typing, parents)
      %i[or_asgn and_asgn].include?(node.type) && %i[lvasgn ivasgn gvasgn].include?(node.children[0].type) ? value_type(node.children[0], typing, parents) : value_type(node, typing, parents)
    end

    # Ruby evaluates the literal once and keeps it as the assignment
    # value on normal completion. An explicit call of []= has no such
    # operator and can return whatever the writer chooses.
    # @rbs node: untyped
    #: (untyped) -> bool
    def string_index_write?(node)
      return false unless ENV["SIGFACTORY_INDEX_WRITE_VALUE"] == "1" && node

      node = node.children.last while node && node.type == :begin
      return false unless node && node.type == :send && node.children[1] == :[]=

      node.location.dot.nil? && node.location.operator&.source == "=" && node.children.last.type == :str
    end

    # The type Steep gives a value, or untyped when a call in it chose one
    # of several overloads by an untyped argument: Steep takes the first
    # overload an untyped argument fits, so the type would hold for that
    # overload alone, as `Array(x)` gives the empty tuple of `Array(nil)`.
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, Hash[untyped, untyped]) -> String
    def value_type(node, typing, parents)
      overload_by_untyped?(node, typing) || untyped_part?(node, typing, parents) ? "untyped" : type_of(node, typing)
    end

    # Whether a value the node can end with is untyped. Steep joins the
    # branches of `if x then y end` with untyped y into nil, so the type
    # of the whole would leave out every value y can be, and the elements
    # of a hash literal the same way (lossy_hash?).
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, ?Hash[untyped, untyped]) -> bool
    def untyped_part?(node, typing, parents = {})
      return false unless node.is_a?(::Parser::AST::Node)

      parts = case node.type
              when :if then node.children.drop(1)
              when :case, :case_match then node.children.drop(1)
              when :when, :in_pattern, :begin, :kwbegin then [node.children.last]
              when :ivasgn, :lvasgn then [node.children[1]]
              # `@x ||= y` ends with the variable as it was or with y, and
              # Steep joins the two and drops an untyped y. The variable as it
              # was has a declared type, or the checker reports it.
              when :or_asgn, :and_asgn then [node.children[1]]
              when :or, :and then node.children
              when :rescue then node.children
              when :resbody then [node.children[2]]
              when :ensure then [node.children[0]]
              end
      return parts.any? { untyped_part?(_1, typing, parents) } if parts
      return true if untyped_value?(node, typing)
      return true if read_from_lossy_hash?(node, typing, parents)

      node.type == :lvar && lost_branch?(node, typing, parents)
    end

    # Whether a hash literal holds a key, a value, or a `**` the checker did
    # not type where its own type names a part it did type. Steep's type of
    # such a literal joins only the typed ones: `{ "a" => 1, "b" => x }`
    # with x untyped is `::Hash[::String, ::Integer]`, so every value read
    # from it would leave out what x can be. Where the joined part is
    # untyped itself, as the values of `{ a: x }` in
    # `::Hash[::Symbol, untyped]`, nothing was left out. A literal of
    # another type, such as a record, is held to every element.
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, ?Hash[untyped, untyped]) -> bool
    def lossy_hash?(node, typing, parents = {})
      key, value = hash_parts(node, typing)
      node.children.any? do |element|
        case element.type
        when :pair
          (key && untyped_element?(element.children[0], typing, parents)) ||
            (value && untyped_element?(element.children[1], typing, parents))
        when :kwsplat then (key || value) && untyped_element?(element.children[0], typing, parents)
        else false
        end
      end
    end

    # Whether the key and the value of a hash literal's own type are
    # typed: both false where the literal is `::Hash[untyped, untyped]` or
    # untyped, both true where it is not a `::Hash` at all.
    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> [bool, bool]
    def hash_parts(node, typing)
      type = typing.type_of(node: node)
      return [false, false] if type.is_a?(Steep::AST::Types::Any)
      return [true, true] unless type.is_a?(Steep::AST::Types::Name::Instance) && type.name.to_s == "::Hash" && type.args.size == 2

      key, value = type.args
      [!key.is_a?(Steep::AST::Types::Any), !value.is_a?(Steep::AST::Types::Any)]
    rescue Steep::Typing::UnknownNodeError
      [true, true]
    end

    # Whether a value is read from a hash literal that left out an untyped
    # element (lossy_hash?): the literal itself, a local whose last write
    # is one, or a call on such a value, as `h["b"]` or `h.values`.
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, Hash[untyped, untyped]) -> bool
    def read_from_lossy_hash?(node, typing, parents)
      return false unless node.is_a?(::Parser::AST::Node)

      case node.type
      when :hash then lossy_hash?(node, typing, parents)
      when :lvar then lost_branch?(node, typing, parents)
      when :send, :csend then read_from_lossy_hash?(node.children[0], typing, parents)
      when :begin, :kwbegin then read_from_lossy_hash?(node.children.last, typing, parents)
      else false
      end
    end

    # Whether an element of a hash literal can hold a value the checker
    # did not type: its own type is untyped, or a value it can end with
    # is, as the untyped branch of `x ? x : 2`, which Steep joins into
    # `::Integer`.
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, Hash[untyped, untyped]) -> bool
    def untyped_element?(node, typing, parents)
      untyped_or_unread?(node, typing) || untyped_part?(node, typing, parents)
    end

    # A node the checker has no type for counts as untyped.
    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> bool
    def untyped_or_unread?(node, typing)
      typing.type_of(node: node).to_s == "untyped"
    rescue Steep::Typing::UnknownNodeError
      true
    end

    # Steep may drop an untyped branch when it joins two types. A local
    # then carries the smaller type to a return. Look back to its last
    # direct write in the enclosing statements, stopping at a new scope.
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, untyped, Hash[untyped, untyped]) -> bool
    def lost_branch?(node, typing, parents)
      name = node.children.first
      # A value kept in the object the local holds changes no type but the
      # type arguments of a container's, as `::Hash[::String, ::Integer]`.
      holder = holds_elements?(begin
        typing.type_of(node: node)
      rescue Steep::Typing::UnknownNodeError
        nil
      end)
      while (parent = parents[node])
        break if LOCAL_SCOPES.include?(parent.type)
        # A block or a loop may run its body again after the read, so a
        # call anywhere in it counts, and a block that takes the name as a
        # parameter holds another local.
        if %i[block numblock itblock while until for while_post until_post].include?(parent.type)
          return true if holder && handed_untyped?(parent, name, typing)
          break if parent.type == :block && declares?(parent.children[1], name)
        end

        if %i[begin kwbegin].include?(parent.type)
          parent.children.take_while { !_1.equal?(node) }.reverse_each do |statement|
            # A call on the local between its write and the read can store
            # an untyped value in it, as `h["v"] = x`, which the checker
            # accepts without changing the local's type.
            return true if holder && handed_untyped?(statement, name, typing)
            next unless statement.type == :lvasgn && statement.children.first == name

            value = statement.children[1]
            # A local assigned an untyped value can have been narrowed
            # since. Only follow a join that looked typed to the checker.
            return !!value && !untyped_value?(value, typing) && untyped_part?(value, typing)
          end
        end
        node = parent
      end
      false
    end

    # Whether the node calls a method on the local with an argument the
    # checker did not type, as `h["v"] = x`, `h.store("v", x)`, or
    # `h << x`: the method may keep the value in the object the local
    # holds, and the local keeps its type. A nested def, class, or module
    # holds other locals.
    # @rbs node: untyped
    # @rbs name: Symbol
    # @rbs typing: untyped
    #: (untyped, Symbol, untyped) -> bool
    def handed_untyped?(node, name, typing)
      return false unless node.is_a?(::Parser::AST::Node)
      return false if LOCAL_SCOPES.include?(node.type)
      # A block that takes the name as a parameter holds another local.
      return handed_untyped?(node.children[0], name, typing) if node.type == :block && declares?(node.children[1], name)

      on_local = ->(receiver) { receiver.is_a?(::Parser::AST::Node) && receiver.type == :lvar && receiver.children.first == name }
      case node.type
      when :send, :csend
        if on_local.(node.children[0])
          arguments = node.children.drop(2).reject { _1.is_a?(::Parser::AST::Node) && _1.type == :block_pass }
          return true if arguments.any? { untyped_element?(_1, typing, {}) }
        end
      when :indexasgn
        return true if on_local.(node.children[0]) && node.children.drop(1).any? { untyped_element?(_1, typing, {}) }
      when :op_asgn, :or_asgn, :and_asgn
        target = node.children[0]
        if %i[send csend indexasgn].include?(target.type) && on_local.(target.children[0])
          return true if untyped_element?(node.children.last, typing, {})
        end
      end
      node.children.any? { handed_untyped?(_1, name, typing) }
    end

    # Whether a type holds elements whose type a stored value can widen:
    # a class instance with type arguments, a tuple, or a record, alone or
    # in a union.
    # @rbs type: untyped
    #: (untyped) -> bool
    def holds_elements?(type)
      case type
      when Steep::AST::Types::Name::Instance then !type.args.empty?
      when Steep::AST::Types::Tuple, Steep::AST::Types::Record then true
      when Steep::AST::Types::Union then type.types.any? { holds_elements?(_1) }
      else false
      end
    end

    # Whether a block's parameters name the local, so the block's reads
    # are of its own local.
    # @rbs args: untyped
    # @rbs name: Symbol
    #: (untyped, Symbol) -> bool
    def declares?(args, name)
      return false unless args.is_a?(::Parser::AST::Node)
      return true if %i[arg optarg restarg kwarg kwoptarg kwrestarg blockarg shadowarg procarg0].include?(args.type) && args.children.first == name

      args.children.any? { declares?(_1, name) }
    end

    # Whether a call in the node passes an untyped argument to a method
    # whose overloads that the call's shape can reach return different
    # types (Overloads.agree?). Where they all return one type, Steep's
    # type holds whichever of them it picked.
    # @rbs node: untyped
    # @rbs typing: untyped
    # @rbs block: bool
    #: (untyped, untyped, ?block: bool) -> bool
    def overload_by_untyped?(node, typing, block: false)
      return false unless node.is_a?(::Parser::AST::Node)
      return false if LOCAL_SCOPES.include?(node.type) || lambda_block?(node)
      # A statement before the last gives the value nothing of its own: the
      # overload it chose reaches a later statement only through a local it
      # writes, as Steep narrows no other variable. A research switch until
      # the scarp that sigfactory pins reads the same.
      if ENV["SIGFACTORY_LAST_STATEMENT"] == "1" && %i[begin kwbegin].include?(node.type)
        *earlier, last = node.children
        return overload_by_untyped?(last, typing) || earlier.any? { writes_local?(_1) && overload_by_untyped?(_1, typing) }
      end
      if %i[block numblock itblock].include?(node.type)
        return overload_by_untyped?(node.children[0], typing, block: true) || node.children.drop(1).any? { overload_by_untyped?(_1, typing) }
      end

      arguments = node.children.drop(2)
      if %i[send csend].include?(node.type) && arguments.any? { untyped_argument?(_1, typing) }
        call = begin
          typing.call_of(node: node)
        rescue StandardError
          nil
        end
        decls = call.respond_to?(:method_decls) ? call.method_decls.to_a : [] #: Array[untyped]
        shape = call_shape(arguments, block)
        return true if decls.any? { |decl| !Overloads.agree?(overloads_of(decl.method_def.member, decl.method_name), shape) }
      end
      node.children.any? { overload_by_untyped?(_1, typing) }
    end

    # Whether the node writes a local variable outside a nested def, class,
    # or module, a write in a block included: the block may run before the
    # next statement.
    # @rbs node: untyped
    #: (untyped) -> bool
    def writes_local?(node)
      return false unless node.is_a?(::Parser::AST::Node)
      return false if LOCAL_SCOPES.include?(node.type)

      node.type == :lvasgn || node.children.any? { writes_local?(_1) }
    end

    # What a call passes, as Overloads reads it.
    # @rbs arguments: Array[untyped]
    # @rbs block: bool
    #: (Array[untyped], bool) -> Overloads::Call
    def call_shape(arguments, block)
      named = arguments.select { _1.is_a?(::Parser::AST::Node) && _1.type == :kwargs }
      pairs = named.flat_map(&:children)
      positional = arguments.reject { named.include?(_1) || (_1.is_a?(::Parser::AST::Node) && _1.type == :block_pass) }
      Overloads::Call.new(
        positionals: positional.count { !(_1.is_a?(::Parser::AST::Node) && _1.type == :splat) },
        splat: positional.any? { _1.is_a?(::Parser::AST::Node) && _1.type == :splat },
        keywords: pairs.filter_map { _1.type == :pair && %i[sym str].include?(_1.children[0].type) ? _1.children[0].children[0].to_s : nil },
        keyword_splat: pairs.any? { _1.type != :pair || !%i[sym str].include?(_1.children[0].type) },
        block: block || arguments.any? { _1.is_a?(::Parser::AST::Node) && _1.type == :block_pass }
      )
    end

    # Each overload of a method as Overloads reads it. An overload that uses
    # type parameters of its own returns what each call makes of them, so
    # its text says nothing alone: it is written as returning a type no
    # other overload can, and so disagrees with every other one.
    # A member that ends in `| ...`, as bigdecimal adds Float#+, keeps the
    # overloads written before it, and the call reaches those too: reading
    # the member alone would let the added overload stand for all of them.
    # So such a member is read as the whole method the definition builder
    # makes, and where that cannot be read, as an overload that takes
    # anything and agrees with nothing.
    # @rbs member: untyped
    # @rbs name: untyped
    #: (untyped, ?untyped) -> Array[Overloads::Overload]
    def overloads_of(member, name = nil)
      overloads = member.respond_to?(:overloads) ? member.overloads.map(&:method_type) : [] #: Array[untyped]
      if member.respond_to?(:overloading?) && member.overloading?
        whole = method_types_of(name)
        return overload_values(overloads) + [Overloads::Overload.new(required: 0, optional: 0, rest: true, required_keywords: [], optional_keywords: [], rest_keywords: true,
                                                                       block: "optional", returns: "<unread>", any: true)] unless whole

        overloads = whole
      end
      overload_values(overloads)
    end

    # Every overload of the method a call reached, as the definition builder
    # joins the declarations of it; nil when the builder cannot say.
    # @rbs name: untyped
    #: (untyped) -> Array[untyped]?
    def method_types_of(name)
      builder = alias_builder or return nil
      definition =
        if name.is_a?(::Steep::InstanceMethodName) then builder.build_instance(name.type_name)
        elsif name.is_a?(::Steep::SingletonMethodName) then builder.build_singleton(name.type_name)
        end #: untyped
      definition&.methods&.[](name.method_name)&.defs&.map(&:type)
    rescue StandardError
      nil
    end

    # @rbs overloads: Array[untyped]
    #: (Array[untyped]) -> Array[Overloads::Overload]
    def overload_values(overloads)
      overloads.each_with_index.map do |method_type, index|
        function = method_type.type
        returns = generic?(method_type) ? "<generic #{index}>" : expanded_alias(function.return_type).to_s
        block = method_type.block && (method_type.block.required ? "required" : "optional")
        if function.is_a?(::RBS::Types::Function)
          Overloads::Overload.new(
            required: function.required_positionals.size + function.trailing_positionals.size,
            optional: function.optional_positionals.size, rest: !function.rest_positionals.nil?,
            required_keywords: function.required_keywords.keys.map(&:to_s), optional_keywords: function.optional_keywords.keys.map(&:to_s),
            rest_keywords: !function.rest_keywords.nil?, block: block, returns: returns, any: false
          )
        else
          Overloads::Overload.new(required: 0, optional: 0, rest: true, required_keywords: [], optional_keywords: [], rest_keywords: true,
                                  block: block, returns: returns, any: true)
        end
      end
    end

    # Whether an overload's type parameters reach what it takes or returns.
    # Signatures tags the arms of a column method with type parameters that
    # the arm names nowhere (Signatures.column_tags); such an arm returns
    # the type it says.
    # @rbs method_type: untyped
    #: (untyped) -> bool
    def generic?(method_type)
      names = method_type.type_params.map(&:name)
      return false if names.empty?

      used = method_type.type.free_variables
      used.merge(method_type.block.type.free_variables) if method_type.block
      names.any? { used.include?(_1) }
    end

    # A type with every alias in it written out, so two overloads that
    # name one type by two names agree. A recursive alias is left as it is
    # past a few steps.
    # @rbs type: untyped
    # @rbs depth: Integer
    #: (untyped, ?Integer) -> untyped
    def expanded_alias(type, depth = 0)
      return type if depth > 8

      if type.is_a?(::RBS::Types::Alias)
        builder = alias_builder or return type
        expanded = begin
          builder.expand_alias2(type.name, type.args)
        rescue StandardError
          nil
        end
        return expanded ? expanded_alias(expanded, depth + 1) : type
      end
      type.respond_to?(:map_type) ? type.map_type { expanded_alias(_1, depth + 1) } : type
    end

    #: () -> untyped
    def alias_builder
      @alias_builder ||= service.signature_services.values.first&.latest_builder
    end

    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> bool
    def untyped_argument?(node, typing)
      return false unless node.is_a?(::Parser::AST::Node)
      return node.children.any? { _1.is_a?(::Parser::AST::Node) && _1.type == :pair && untyped_value?(_1.children[1], typing) } if %i[hash kwargs].include?(node.type)

      untyped_value?(%i[splat block_pass kwsplat].include?(node.type) ? node.children[0] : node, typing)
    end

    # Whether Steep gave the value untyped. A node Steep kept no type for,
    # such as a literal in the keywords of a call, is not one.
    # @rbs node: untyped
    # @rbs typing: untyped
    #: (untyped, untyped) -> bool
    def untyped_value?(node, typing)
      typing.type_of(node: node).to_s == "untyped"
    rescue Steep::Typing::UnknownNodeError
      false
    end

    # @rbs node: untyped
    #: (untyped) -> [Integer, Integer]
    def place(node)
      expression = node.location.expression
      [expression.line, expression.column]
    end

    # @rbs root: untyped
    #: (untyped) -> Hash[untyped, untyped]
    def parents_of(root)
      # Parser's nodes compare by structure, so two equal calls in different
      # places would share one parent.
      parents = {} #: Hash[untyped, untyped]
      parents.compare_by_identity
      queue = [root].compact
      until queue.empty?
        node = queue.shift
        node.children.each do |child|
          next unless child.is_a?(::Parser::AST::Node)

          parents[child] = node
          queue << child
        end
      end
      parents
    end
  end
end

# frozen_string_literal: true
# rbs_inline: enabled

require "digest"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require_relative "assigned"
require_relative "baseline"
require_relative "call_shapes"
require_relative "collection_flow"
require_relative "contracts"
require_relative "declarations"
require_relative "facts"
require_relative "false_signatures"
require_relative "init"
require_relative "ledger"
require_relative "inputs"
require_relative "outline"
require_relative "reassigned"
require_relative "parameters"
require_relative "plain"
require_relative "plain_shadows"
require_relative "closed_world"
require_relative "redefined"
require_relative "rake_files"
require_relative "receivers"
require_relative "replaced"
require_relative "spec_constants"
require_relative "core_ivar"
require_relative "results"
require_relative "signatures"
require_relative "view_variables"

module Sigfactory
  # The files sigfactory owns in an app: .sigfactory/facts.json,
  # .sigfactory/baseline.json, the signatures under sig/sigfactory/, and the
  # cache of the library signatures under .sigfactory/cache/, which only
  # Declarations reads and writes. It knows when each is stale and how to
  # bring it up to date; it boots the app only in a child process, and only
  # when a file the facts depend on changed.
  class Workspace
    FACTS = ".sigfactory/facts.json" #: String
    BASELINE = ".sigfactory/baseline.json" #: String
    RESULTS = ".sigfactory/results.json" #: String
    # Research (SIGFACTORY_LEDGER=1): each decision with what it stands on
    # (Ledger), and the untyped rows where a type is first lost.
    LEDGER = ".sigfactory/ledger.tsv" #: String
    LEDGER_ROOTS = ".sigfactory/ledger_roots.tsv" #: String
    CACHE = ".sigfactory/cache/declarations.json" #: String
    SIGNATURES = "sig/sigfactory" #: String
    RUNNER = File.expand_path("runner.rb", File.dirname(__FILE__)) #: String

    # The app did not boot, or Reflect failed inside it.
    class BootFailed < StandardError
      attr_reader :output #: String

      # @rbs message: String
      # @rbs output: String
      def initialize(message, output) #: void
        super(message)
        @output = output
      end
    end

    attr_reader :root #: String

    # The types of library methods that the app gets where their
    # contracts stand in it: the app is asked about the methods they
    # stand on, and the signatures are written by its answers.
    attr_reader :contracts #: Array[Contracts::Contract]

    # @rbs @unheld: String?
    # @rbs @closed_world: bool
    # @rbs @hypotheses: Array[String]
    # @rbs @closed_world_unread: Hash[String, String]?
    # @rbs @foreign: [Hash[String, String], String?]?

    # The contracts given, with those that assume a premise the app says
    # does not hold (`Sigfactory.does_not_hold` in config/sigfactory.rb)
    # marked withdrawn: they never stand, so their types stay untyped. A config that cannot be read that way, or
    # a sentence no contract assumes, stops the next read of the facts.
    # @rbs root: String
    # @rbs contracts: Array[Contracts::Contract]
    def initialize(root, contracts: Contracts.shipped) #: void
      @root = File.expand_path(root)
      @contracts = contracts
      @unheld = nil
      # The hypotheses the types of a run stand on, recorded with them.
      @hypotheses = [] #: Array[String]
      # Research: the closed-world rule for public parameters (Parameters.decide_public).
      @closed_world = ENV["SIGFACTORY_CLOSED_WORLD"] == "1" #: bool
      config = File.join(@root, Init::CONFIG)
      return unless File.file?(config)

      withdrawn = Plain.withdrawn(File.read(config, encoding: "UTF-8"))
      @closed_world &&= !withdrawn.any? { _1.last == Parameters::CLOSED_WORLD }
      @contracts, unknown = Contracts.withdraw(contracts, withdrawn.map(&:last) - [Parameters::CLOSED_WORLD])
      line = withdrawn.find { unknown.include?(_1.last) }&.first
      @unheld = "config/sigfactory.rb:#{line}: no type sigfactory ships assumes #{unknown.first.inspect}; copy the sentence from sigfactory assumed" if line
    rescue Plain::Unreadable => e
      @unheld = e.message
    end

    # The facts as written, or nil when there are none this sigfactory can read.
    #: () -> Facts?
    def facts
      path = File.join(@root, FACTS)
      File.file?(path) ? Facts.load(path) : nil
    rescue Facts::Invalid
      nil
    end

    # The shelf as committed, or nil when the app has none. A file this
    # sigfactory cannot read raises Baseline::Invalid.
    #: () -> Baseline?
    def baseline
      path = File.join(@root, BASELINE)
      File.file?(path) ? Baseline.parse(File.read(path, encoding: "UTF-8")) : nil
    end

    # Writes the shelf unless the file already holds it, and says whether it
    # wrote. The text goes to a scratch file first, so a run that stops
    # halfway leaves the old shelf, not half of a new one.
    # @rbs shelf: Baseline
    #: (Baseline) -> bool
    def write_baseline(shelf)
      path = File.join(@root, BASELINE)
      text = shelf.to_json
      return false if File.file?(path) && File.read(path, encoding: "UTF-8") == text

      FileUtils.mkdir_p(File.dirname(path))
      scratch = "#{path}.#{Process.pid}"
      File.write(scratch, text)
      File.rename(scratch, path)
      true
    end

    # A path as the app root sees it, for a path given from where the
    # command runs.
    # @rbs path: String
    #: (String) -> String
    def relative(path)
      full = File.expand_path(path, Dir.pwd)
      full.start_with?("#{@root}/") ? full.delete_prefix("#{@root}/") : path
    end

    # The first input file that changed since the facts were written, nil
    # when none did.
    # @rbs facts: Facts
    #: (Facts) -> String?
    def changed_input(facts) = facts.inputs.reread(@root).changes_since(facts.inputs).first

    # Whether another Ruby wrote the facts than the one that runs now.
    # sigfactory boots the app on the Ruby it runs on itself, so this is
    # the Ruby a read of the app would see. No file among the inputs says
    # it: an app can name its Ruby in many places or in none.
    # @rbs facts: Facts
    #: (Facts) -> bool
    def other_ruby?(facts) = facts.ruby != Inputs::RUBY

    # Boots the app in a child process, reads its models, asks it about
    # each name the claims of the app's own signature files name, and
    # writes the facts. The child writes to a scratch file, and the facts
    # file is replaced only by facts that parse.
    # declared names the classes and modules the signatures the app reads
    # declare; with it, the facts describe the ones the app's code leans on
    # that none of them declares. nil leaves those out.
    # referenced lists the constants the app's checked code names that
    # nothing sigfactory read defines, and the classes and modules it
    # defines that no signature declares, which the app is asked about too.
    # read names the standard libraries whose signatures are among the
    # declared ones. With declared, the app is asked which of RBS's
    # standard libraries it can call.
    # @rbs claims: FalseSignatures::Claims
    # @rbs declared: Array[String]?
    # @rbs referenced: Array[Facts::Reference]?
    # The app is also asked which body each method the contracts stand
    # on has, and whether Ruby runs it.
    # @rbs read: Array[String]
    # checked names the files the Steepfile checks, from the root: a
    # plain project is read from them.
    # @rbs checked: Array[String]
    # helpers lists each file a test helper requires, with the helper.
    # @rbs helpers: Array[[String, String]]
    # rake says whether the checked files hold a Rake file, so Reflect
    # reads how Rake runs one.
    # @rbs rake: bool
    #: (FalseSignatures::Claims, ?Array[String]?, ?Array[Facts::Reference]?, ?Array[String], ?checked: Array[String], ?helpers: Array[[String, String]], ?rake: bool) -> Facts
    def reflect(claims, declared = nil, referenced = nil, read = [], checked: [], helpers: test_requires, rake: checked.any? { RakeFiles.file?(_1) })
      reason = unbootable
      raise BootFailed.new(reason, "") if reason
      return read_text(declared, referenced, read, checked) if plain?

      rails = File.join(@root, "bin/rails")
      FileUtils.mkdir_p(File.join(@root, ".sigfactory"))
      scratch = File.join(@root, ".sigfactory", "facts.#{Process.pid}.json")
      request = File.join(@root, ".sigfactory", "request.#{Process.pid}.json")
      begin
        libraries = ({ asked: Signatures::STANDARD_LIBRARIES.sort, read: read.sort } if declared)
        groups = @contracts.select { !_1.spec_groups.empty? }
        delegates = @contracts.select { _1.answered.any?(&:on_include) }.map do |contract|
          { sources: contract.answered.filter_map(&:on_include), bodies: Contracts.asked([contract]).map(&:to_h) }
        end
        group_names = groups.flat_map { _1.spec_groups.values }
        group_rules = @contracts.select { (_1.helper_tests + _1.routed_tests).intersect?(group_names) }
        lets = @contracts.select { _1.forwards.include?(Specs::LET) }
        matchers = @contracts.select { _1.forwards.include?(Specs::DECLARATION) || _1.answered.any? { |answer| %w[custom_matchers negated_matchers].include?(answer.expands.to_s) } }
        bodies = Contracts.asked(@contracts).map(&:to_h)
        answering = Contracts.answering(@contracts)
        forwarded = @contracts.flat_map(&:answered).filter_map(&:forwards_to).to_set
        typed = Contracts.typed(@contracts).map { |owner, name, expands| { owner: owner, name: name, expands: expands, answered_by: answering[[owner, name]], public_call: (true if forwarded.include?("#{owner}##{name}")) }.compact }
        # The child needs only the contracts of modules a require adds.
        # Keep templates and singleton methods with the boot that fills them.
        patches = @contracts.filter_map do |contract|
          member = contract.typed.first
          next unless member && contract.typed.one? && !member.expands && !member.owner.end_with?(Signatures::SINGLETON)

          { owner: member.owner, name: member.name, bodies: Contracts.asked([contract]).map(&:to_h) }
        end
        expanded = Contracts.expanded(@contracts)
        File.write(request, JSON.generate({ answers: claims.request.transform_values(&:to_h), declared: declared, referenced: referenced&.map(&:to_h), libraries: libraries,
                                            bodies: (bodies unless bodies.empty?), typed_methods: (typed unless typed.empty?),
                                            expansions: (expanded unless expanded.empty?),
                                            test_libraries: ({ patches: patches, requires: helpers.map { |feature, helper| { feature: feature, helper: helper } }, modules: Specs::FRAMEWORKS.keys,
                                                               matcher_bodies: Contracts.asked(matchers).map(&:to_h), groups: groups.flat_map { _1.spec_groups.to_a }.to_h, shared: groups.flat_map(&:spec_shared), delegates: delegates, folders: groups.flat_map { _1.spec_folders.to_a }.to_h, group_bodies: Contracts.asked(groups + group_rules + lets).map(&:to_h) } if declared),
                                            rake_files: ({ feature: RakeFiles::FEATURE } if declared && rake) }),
                   encoding: "UTF-8")
        output, status = unbundled { Open3.capture2e(RbConfig.ruby, rails, "runner", RUNNER, scratch, request, chdir: @root) }
        unless status.success? && File.file?(scratch)
          raise BootFailed.new("bin/rails runner failed while sigfactory read the app's models (exit #{status.exitstatus})", output)
        end

        facts = Facts.load(scratch)
        File.write(File.join(@root, FACTS), facts.to_json)
        facts
      ensure
        FileUtils.rm_f([scratch, request])
      end
    end

    # Why sigfactory can read neither a Rails app nor a plain project
    # here, nil when it can.
    #: () -> String?
    def unbootable
      return nil if File.file?(File.join(@root, "bin/rails")) || plain?

      gemspecs = Dir.glob("*.gemspec", base: @root)
      if gemspecs.size > 1
        "there is no bin/rails in #{@root}, and #{gemspecs.size} gemspecs; sigfactory reads a project with exactly one"
      else
        "there is no bin/rails and no gemspec in #{@root}; run sigfactory from the root of a Rails app or of a gem"
      end
    end

    # Whether the root is a project with no Rails app: one gemspec and no
    # bin/rails. sigfactory reads its code as text and runs none of it,
    # neither the project's own nor its gems'.
    #: () -> bool
    def plain? = !File.file?(File.join(@root, "bin/rails")) && Dir.glob("*.gemspec", base: @root).size == 1

    # The facts of a plain project, from its text alone, written as
    # reflect writes a booted app's. Its classes and modules come from the
    # checked files on every run (outlines), so the facts hold none, and
    # the parts that only a booted Rails app answers are empty. The
    # answers about its own signature files stay empty too: nothing but a
    # run of the code could say whether one is false, so FalseSignatures
    # says nothing of them. The methods the contracts stand on are not
    # answered either, so no contract stands.
    # @rbs declared: Array[String]?
    # @rbs referenced: Array[Facts::Reference]?
    # @rbs read: Array[String]
    # @rbs checked: Array[String]
    #: (Array[String]?, Array[Facts::Reference]?, Array[String], Array[String]) -> Facts
    def read_text(declared, referenced, read, checked)
      config = File.join(@root, Init::CONFIG)
      switches = Plain.switches(File.file?(config) ? File.read(config, encoding: "UTF-8") : nil)
    rescue Plain::Unreadable => e
      raise BootFailed.new(e.message, "")
    else
      libraries = if declared
                    asked = Signatures::STANDARD_LIBRARIES.sort
                    texts = checked.select { _1.end_with?(".rb") }.sort.map { File.read(File.join(@root, _1), encoding: "UTF-8") }
                    lock = File.join(@root, "Gemfile.lock")
                    loaded = Plain.libraries(texts, File.file?(lock) ? File.read(lock, encoding: "UTF-8") : nil, asked)
                    Facts::Libraries.new(asked: asked, loaded: loaded, read: loaded & read)
                  end
      empty = [] #: Array[untyped]
      facts = Facts.new(
        read_from: "text", ruby: Inputs::RUBY, rails: "", inputs: Inputs.read(@root, [*Inputs::PLAIN, *Inputs::SIGNATURES]),
        routes: empty, route_extensions: empty, route_helpers: empty, namespaces: empty, models: empty, tableless: empty, unloaded: empty,
        outside: (empty if declared), referenced: referenced, indexed: {}, installations: {}, delegate_links: {}, libraries: libraries, bodies: nil, typed_methods: nil, expansions: nil,
        patches: empty, views: empty, controllers: empty, templates: empty, config_options: empty, load_hooks: empty, answers: empty,
        types_from_bodies: switches.fetch("types_from_bodies"), check_templates: switches.fetch("check_templates"), check_tests: switches.fetch("check_tests"), check_db: switches.fetch("check_db"), check_tasks: switches.fetch("check_tasks"), check_scripts: switches.fetch("check_scripts"), check_config: switches.fetch("check_config"), spec_constants: switches.fetch("spec_constants"),
        untyped_constants: empty, constants: empty, anonymous_concerns: empty, application_object: nil, test_libraries: nil, rake_files: nil
      )
      FileUtils.mkdir_p(File.join(@root, ".sigfactory"))
      path = File.join(@root, FACTS)
      text = facts.to_json
      File.write(path, text) unless File.file?(path) && File.read(path, encoding: "UTF-8") == text
      facts
    end

    # The facts, read again from the app when they are missing, when a
    # file they depend on changed, or when the claims of the app's own
    # signature files name something the facts do not answer. When only a
    # signature input changed, such as one of the app's own signature
    # files, and the facts answer every name the claims name, the facts
    # stand without a boot: their record of the inputs is brought up to
    # date, and they keep the answers the claims still ask for.
    # Facts read with no declarations to hold the classes and modules
    # outside the app's code against, as sigfactory facts reads them, are
    # read again too, and so are facts that another Ruby wrote.
    # libraries says the declarations hold the libraries the Steepfile
    # names; without them, nothing says which classes outside the app's
    # code have a signature, so the facts describe none.
    # The constants the checked files name that nothing sigfactory read
    # defines are asked about too, and facts that were not asked about one
    # of them are read again: the checked files include ones, such as the
    # tests, that are no input of the facts.
    # reading names the standard libraries whose signatures the
    # declarations hold. Facts read with others of the ones the app can
    # call are read again: the app says what a gem added to a class of
    # Ruby's only for a class that was declared when it was asked, as Date
    # is once the date library is read. So are facts that were not asked
    # about a standard library this RBS ships.
    # @rbs declared: Declarations
    # @rbs libraries: bool
    # @rbs checked: Array[String]
    # So are facts that do not answer for a method a contract stands on,
    # as the facts an older sigfactory wrote do not.
    # @rbs reading: Array[String]
    #: (Declarations, libraries: bool, ?checked: Array[String], ?reading: Array[String]) -> Facts
    def fresh_facts(declared, libraries:, checked: [], reading: [])
      unheld = @unheld
      raise BootFailed.new(unheld, "") if unheld

      claims = declared.claims
      names = (declared.names if libraries)
      # The text of a plain project is read again on every run: it costs a
      # parse of the checked files, as the outlines do, and boots nothing.
      return reflect(claims, names, (unknown_references(checked, declared) if libraries), reading, checked: checked) if plain?
      current = facts
      referenced = (unknown_references(checked, declared) if libraries)
      asked = current&.referenced
      unasked = referenced && (asked.nil? || !(referenced - asked).empty?)
      known = current&.libraries
      unread = libraries && (known.nil? || known.read != (known.loaded & reading) || !(Signatures::STANDARD_LIBRARIES - known.asked).empty?)
      helpers = test_requires
      # The facts follow the requires of the test helpers, which no input names.
      unrequired = libraries && current&.test_libraries&.map { [_1.feature, _1.helper] } != helpers
      # And whether a checked file is a Rake file, which no input names either.
      rake = libraries && checked.any? { RakeFiles.file?(_1) }
      unraked = current && current.rake_files.nil? == rake
      return reflect(claims, names, referenced, reading, helpers: helpers, rake: rake) if current.nil? || other_ruby?(current) || (libraries && current.outside.nil?) || unasked || unread || unrequired || unraked || claims.unanswered(current.answers) || Contracts.unanswered?(@contracts, current.bodies, current.typed_methods, current.expansions)

      inputs = current.inputs.reread(@root)
      changes = inputs.changes_since(current.inputs)
      return current if changes.empty?
      return reflect(claims, names, referenced, reading, helpers: helpers, rake: rake) unless changes.all? { Inputs.signature_only?(_1) }

      refreshed = current.with(inputs: inputs, answers: claims.kept(current.answers))
      File.write(File.join(@root, FACTS), refreshed.to_json)
      refreshed
    end

    # The facts with the values a run fills from the checked files
    # (Contracts::CHECKED_EXPANSIONS), which the facts never keep: the
    # spec constants and names of dynamic matchers in those files. Signatures
    # keeps the ones whose predicate a class or module holds.
    # @rbs facts: Facts
    # @rbs checked: Array[String]
    # @rbs declared: Declarations
    #: (Facts, Array[String], Declarations) -> Facts
    def with_checked(facts, checked, declared)
      local = SpecConstants.new if facts.check_tests && facts.spec_constants
      names = [] #: Array[String]
      rows = {} #: Hash[String, Array[Hash[String, String]]]
      checked.sort.each do |path|
        next unless local || path.end_with?(".rb")
        text = File.read(File.join(@root, path), encoding: "UTF-8")
        local&.read(path, text)
        next unless path.end_with?(".rb")

        names.concat(Outline.matchers(text))
        Outline.custom_matchers(text).each do |source, name, line|
          entry = name ? { "accessor" => name } : { "place" => "#{path}:#{line}" }
          (rows[source] ||= []) << entry
        end
      end
      rows["predicate_matchers"] = names.uniq.sort.map { { "accessor" => _1 } } unless names.empty?
      if local
        names_to_add = local.names.reject { declared.declared?(_1) || facts.namespace(_1) || facts.untyped_constants.include?(_1) }
        facts = facts.with(constants: facts.constants | names_to_add) unless names_to_add.empty?
      end
      return facts if rows.empty?

      facts.with(expansions: (facts.expansions || {}).merge(rows.transform_values(&:uniq)))
    end

    # The test helpers that load the libraries of the tests, from the root.
    TEST_HELPERS = %w[test/test_helper.rb spec/spec_helper.rb spec/rails_helper.rb].freeze #: Array[String]

    # Each file the test helpers require by a literal name, with the first
    # helper that does, from the root, in the order they are read: the
    # helpers, and each file under test/ or spec/ they require_relative by
    # a literal path. Nothing of them runs.
    #: () -> Array[[String, String]]
    def test_requires
      found = {} #: Hash[String, String]
      mocks = {} #: Hash[String, Symbol]
      queue = TEST_HELPERS.select { File.file?(File.join(@root, _1)) }
      read = Set.new #: Set[String]
      while (path = queue.shift)
        next unless read.add?(path)

        program = Prism.parse_file(File.join(@root, path)).value
        choice = Specs.mock_choice(program)
        mocks[path] = choice if choice
        Specs.requires(program).each do |kind, name|
          if kind == :require
            found[name] ||= path
          else
            full = File.expand_path(name.end_with?(".rb") ? name : "#{name}.rb", File.dirname(File.join(@root, path)))
            relative = full.delete_prefix("#{File.expand_path(@root)}/")
            # The app's boot loads config/environment.rb and what it requires.
            queue << relative if relative != full && relative.start_with?("test/", "spec/") && File.file?(full)
          end
        end
      end
      # Ask for the file the chosen adapter loads in the same isolated
      # reader as the literal requires. Its presence in the lock says
      # nothing about the choice.
      helper = mocks.keys.first
      if helper && mocks.values == [:rspec] && (found.key?("rspec/rails") || found.key?("rspec/core"))
        found["rspec/core/mocking_adapters/rspec"] ||= helper
      end
      found.to_a
    end

    # The constants the checked files name that neither a signature nor
    # the source sigfactory reads defines, by where they are written. A
    # name in a path counts once it means a class or module that one of
    # those defines, as Signatures resolves it.
    # The facts do not count as defining a name. A constant that means a
    # model of a library was left out of a later request once the facts
    # held the model, so two reads of one app wrote facts that differed
    # by the command that ran, and a later read dropped what an earlier
    # one had asked. The request follows from the files alone, so every
    # read of the same files asks the same, and the outside classes and
    # modules the facts describe are asked about again. The price is one
    # more read of the app when a checked file first names a class that
    # only the booted app defines.
    # The classes of Rails that a model's signature names are asked about
    # in the same way where no signature declares them, as in an app with
    # no RBS collection.
    # So is every class and module the source defines that no signature
    # declares: the text does not say whether `class ActiveSupport::TestCase`
    # in a test helper opens a class of a library or makes a new one, and
    # the booted app does.
    # So is every class and module that a contract's type names: the type
    # can be written only where the signatures know them. And so is the
    # owner of each method a contract types: a module that answers the
    # name ahead of another owner, as a test helper ahead of a
    # controller's, keeps that one untyped unless it has the same type.
    # @rbs checked: Array[String]
    # @rbs declared: Declarations
    #: (Array[String], Declarations) -> Array[Facts::Reference]
    def unknown_references(checked, declared)
      # A Rake file names the classes of Rake, which the boot does not load.
      sources = checked.select { _1.end_with?(".rb") || RakeFiles.file?(_1) }.sort.map { File.read(File.join(@root, _1), encoding: "UTF-8") }
      outlines = sources.flat_map { Outline.of(_1, hooks: HOOKS) }
      outlined = outlines.map(&:name).uniq
      defined = Set.new(outlined)
      known = ->(name) { defined.include?(name) || declared.declared?(name) } #: ^(String) -> bool
      written = sources.flat_map { Outline.references(_1) }.uniq.filter_map do |reference|
        next if known.call(Signatures.resolve(reference, known).delete_prefix("::"))

        Facts::Reference.new(path: reference.path, nesting: reference.nesting)
      end
      none = [] #: Array[String]
      # A mailer's action called on the class returns the delivery, which
      # no checked code names. Without a declaration Signatures writes the
      # action untyped, so the booted app is asked for the delivery and the
      # message it hands calls to, as for the classes a model names.
      mailer = outlines.any? { _1.superclass&.path&.delete_prefix("::") == Signatures::MAILER_BASE }
      library = mailer ? Signatures::LIBRARY_CLASSES + Signatures::MAILER_CLASSES : Signatures::LIBRARY_CLASSES
      named = library.reject { declared.declared?(_1) }.map { Facts::Reference.new(path: _1, nesting: none) }
      opened = outlined.reject { declared.declared?(_1) }.map { Facts::Reference.new(path: "::#{_1}", nesting: none) }
      members = @contracts.flat_map(&:typed)
      # A member made for each value of the app names its owner with a key,
      # such as a model of the app, which the app's own code already names.
      # A guard and a name a library answers name their owner and the
      # classes their type names.
      guards = @contracts.flat_map(&:guards)
      # A forwarded method needs a skeleton only where the checked code
      # names its owner. Loading a test class just for that method also
      # mixes the testing modules into an otherwise ordinary controller.
      answered = @contracts.flat_map(&:answered).reject { _1.reads || _1.forwards_to || _1.on_include }
      owners = members.map { _1.owner.delete_suffix(Signatures::SINGLETON) } | guards.map(&:owner) | guards.flat_map { _1.type.scan(Contracts::NAMED).flatten } |
               answered.map(&:owner) | answered.flat_map { _1.type.scan(Contracts::NAMED).flatten }
      typed = (Contracts.names(members) | owners).reject { declared.declared?(_1) || _1.include?("%{") }.map { Facts::Reference.new(path: "::#{_1}", nesting: none) }
      # The class of an example group's class is RSpec's, which the checked
      # code never names (Specs).
      grouped = sources.any? { |text| Specs::GROUPS.any? { text.include?(_1) } && Outline.of(text, path: "spec").any? { _1.name.start_with?("#{Specs::NAMESPACE}::") } }
      groups = grouped && !declared.declared?(Specs::EXAMPLE_GROUP) ? [Facts::Reference.new(path: "::#{Specs::EXAMPLE_GROUP}", nesting: none)] : [] #: Array[Facts::Reference]
      (written + named + opened + typed + groups).uniq.sort_by { [_1.path, _1.nesting] }
    end

    # The calls whose block Rails runs once the framework it names loads,
    # or before each request in development and once at boot otherwise.
    # An app defines a class there, such as one that extends Action Text,
    # so the class is there whenever the code that uses it runs.
    HOOKS = %w[
      ActiveSupport.on_load
      Rails.application.config.to_prepare Rails.application.reloader.to_prepare Rails.configuration.to_prepare
      Rails.application.config.after_initialize Rails.configuration.after_initialize
    ].freeze #: Array[String]

    # The classes and modules of the checked files, paths from the root,
    # that the app's autoloaders do not load, such as its tests: Reflect
    # never sees them. They are read from the files as they are now, on
    # every run, and the facts do not keep them, so they cannot go stale.
    # In a loaded file the text supplies private constants and the
    # spelling of a mixin Ruby knows only as an anonymous module.
    # @rbs facts: Facts
    # @rbs checked: Array[String]
    # @rbs group_reasons: Hash[String, String]
    #: (Facts, Array[String], ?group_reasons: Hash[String, String]) -> Array[Outline::Namespace]
    def outlines(facts, checked, group_reasons: {})
      tags = [] #: Array[String]
      matchers = facts.check_tests && Contracts.unforwarded(@contracts, (facts.test_libraries || []).flat_map(&:group_bodies), Specs::DECLARATION).nil?
      # The autoloaders can load a host outside the checker's paths.
      checking = checked.to_set
      included = [] #: Array[Specs::Included]
      types = {} #: Hash[String, String]
      derived = false
      inference = false
      groups = {} #: Hash[String, [String, Specs::Group]]
      others = [] #: Array[Symbol]
      empty = [] #: Array[String]
      extra = facts.route_extensions.empty? ? empty : facts.inputs.files.keys.select { _1.end_with?(".rb") && facts.inputs.autoloaded?(_1) } - facts.unloaded
      mixed = [] #: Array[[String, String, Outline::Reference]]
      prepended = [] #: Array[String]
      found = (checked | extra).sort.flat_map do |path|
        text = File.read(File.join(@root, path), encoding: "UTF-8")
        prepended.concat(Outline.prepended(text))
        tags.concat(Outline.tags(text)) if checking.include?(path)
        if checking.include?(path) && text.include?("configure")
          program = Prism.parse(text).value
          included.concat(Specs.included(program))
          others.concat(Specs.other_frameworks(program))
          others << :mock_with if text.include?("mock_with") && Specs.mock_choice(program) == :unknown
          inference ||= %w[spec/spec_helper.rb spec/rails_helper.rb].include?(path) && Specs.inference?(program)
        end
        derived ||= checking.include?(path) && text.include?("define_derived_metadata")
        if !facts.inputs.autoloaded?(path) || facts.unloaded.include?(path)
          if checking.include?(path) && (path.start_with?("spec/") || text.include?("type"))
            parsed = Prism.parse(text)
            if parsed.success?
              Specs.groups(parsed.value, path).each do |group|
                types[group.name] = group.type if group.type
                groups[group.name] = [path, group] if path.start_with?("spec/")
              end
            end
          end
          mixed.concat(Outline.mixed_at_top(text))
          Outline.of(text, matchers: matchers && path.start_with?("spec/"), hooks: RakeFiles.file?(path) ? HOOKS + RakeFiles::IN_PLACE : HOOKS, path: path)
        elsif (checking.include?(path) && text.include?("private_constant")) || (!facts.route_extensions.empty? && text.include?(Outline::ROUTES))
          Outline.of(text, hooks: HOOKS).filter_map do |found|
            next unless facts.namespace(found.name)

            routes = found.extends.select { _1.path == Outline::ROUTES && facts.route_extensions.include?(found.name) }
            private_names = checking.include?(path) ? found.private_constants : empty
            next if private_names.empty? && routes.empty?

            found.with(superclass: nil, includes: [], extends: routes, private_constants: private_names, constants: [], defined_methods: [], record: nil)
          end
        else
          []
        end
      end
      # Derived metadata can change a group's type after its call is
      # written, so a module chosen by type is read only where none is.
      unless groups.empty?
        rails = spec_mixins(facts, found, groups, types, inference, derived, group_reasons)
        included = rails + included
      end
      included = included.reject(&:type) if derived
      found = mixed_at_top(found, mixed) unless mixed.empty?
      # A module prepended to a class comes before its attribute writer,
      # and before the one an alias copies (Outline.prepended), in any file.
      unless prepended.empty?
        found = found.map do |space|
          kept = prepended.include?(Outline::ANY_CLASS) || prepended.include?(space.name.split("::").last.to_s) ? space.defined_methods.map { _1.attribute_writer ? _1.with(attribute_writer: false) : _1 } : space.defined_methods
          space.with(defined_methods: kept)
        end
      end
      # A test library's module joins every group where no file chose
      # another framework for it.
      tested = facts.test_modules.reject { others.include?(Specs::FRAMEWORKS.fetch(_1, :none)) }.map { Specs::Included.new(path: _1, type: nil) }
      included = [*tested, *included]
      found = in_every_group(found, included.uniq, types) unless included.empty?
      # A plain project boots no Rails, so no signature it reads declares the
      # tag builder, and reopening it would make the whole environment fail;
      # there a call on `tag` is the project's own method.
      tags.empty? || facts.read_from == "text" ? found : [*found, tag_builder(tags.uniq.sort)]
    end

    # The modules a file mixes in at its top into a class another file
    # defines (Outline.mixed_at_top), added to that class's outline. A
    # class no outline defines is left as the facts hold it: the booted
    # app answers its ancestors itself, and a plain project would need a
    # declaration the text does not give.
    # @rbs found: Array[Outline::Namespace]
    # @rbs mixed: Array[[String, String, Outline::Reference]]
    #: (Array[Outline::Namespace], Array[[String, String, Outline::Reference]]) -> Array[Outline::Namespace]
    def mixed_at_top(found, mixed)
      by_target = mixed.group_by(&:first)
      seen = Set.new #: Set[String]
      found.map do |namespace|
        next namespace if seen.include?(namespace.name)

        rows = by_target.fetch(namespace.name, nil) or next namespace
        seen << namespace.name
        includes = rows.select { _2 == "include" }.map(&:last)
        extends = rows.select { _2 == "extend" }.map(&:last)
        namespace.with(includes: namespace.includes | includes, extends: namespace.extends | extends)
      end
    end

    # Nested groups inherit their parent's modules. Only an outer group
    # with no type can take a type from its folder.
    # @rbs facts: Facts
    # @rbs found: Array[Outline::Namespace]
    # @rbs groups: Hash[String, [String, Specs::Group]]
    # @rbs types: Hash[String, String]
    # @rbs inference: bool
    # @rbs derived: bool
    # @rbs reasons: Hash[String, String]
    #: (Facts, Array[Outline::Namespace], Hash[String, [String, Specs::Group]], Hash[String, String], bool, bool, Hash[String, String]) -> Array[Specs::Included]
    def spec_mixins(facts, found, groups, types, inference, derived, reasons)
      rules = @contracts.select { !_1.spec_groups.empty? }
      libraries = facts.test_libraries || []
      bodies = libraries.flat_map(&:group_bodies)
      modules = libraries.flat_map(&:group_modules)
      answers = Contracts.standing(rules, bodies)
      rule = answers.find(&:stands?)&.contract
      missing = answers.first&.broken&.first
      outer = found.select { _1.superclass&.path == "::#{Specs::EXAMPLE_GROUP}" }.to_set(&:name)
      groups.each do |name, pair|
        path, group = pair
        next if !outer.include?(name) && group.infer

        type = group.type
        if !derived && rule && inference && group.infer && outer.include?(name)
          folder = path.split("/")[1]
          type = rule.spec_folders[folder] if folder
          types[name] = type if type
        end
        reason = if derived
                   "derived metadata can change the group type"
                 elsif !rule
                   missing && !bodies.empty? ? "#{missing.method_name} #{missing.here}" : "no helper loaded a checked Rails spec configuration"
                 elsif !type
                   group.infer ? "no literal type or enabled folder rule gives the group a type" : "the group type is not a literal symbol"
                 elsif !(mod = rule.spec_groups[type]) || !modules.include?(mod)
                   "no checked module for the spec type #{type}"
                 end
        reasons["#{path}:#{group.line}"] = reason if reason
      end
      return [] unless rule

      # A derived type can change the conditional modules, but the
      # library includes its matchers even in a group with no type.
      shared = rule.spec_shared.filter_map { |mod| Specs::Included.new(path: mod, type: nil) if modules.include?(mod) }
      return shared if derived

      # A group module that is a concern brings the concerns it depends on,
      # which a class includes ahead of it, where the rule's reading of
      # Active Support's include stands with the rest of it.
      dependencies = libraries.map(&:group_dependencies).reduce({}, :merge) #: Hash[String, Array[String]]
      shared + rule.spec_groups.flat_map do |type, mod|
        next [] unless modules.include?(mod)

        [*dependencies.fetch(mod, []), mod].map { Specs::Included.new(path: _1, type: type) }
      end
    end

    # The outlines with the modules that `config.include` mixes into
    # example groups: a module for every group added to each group that
    # RSpec makes a subclass of its own ExampleGroup, and one chosen by
    # type to each group whose call gives that type (types, by the name of
    # its class). The groups in them inherit them, as their classes are
    # subclasses.
    # @rbs found: Array[Outline::Namespace]
    # @rbs included: Array[Specs::Included]
    # @rbs types: Hash[String, String]
    #: (Array[Outline::Namespace], Array[Specs::Included], Hash[String, String]) -> Array[Outline::Namespace]
    def in_every_group(found, included, types)
      top = "::#{Specs::EXAMPLE_GROUP}"
      found.map do |outline|
        type = types[outline.name]
        mixed = included.select { |mixin| mixin.type.nil? ? outline.superclass&.path == top : mixin.type == type }
        next outline if mixed.empty?

        outline.with(includes: [*outline.includes, *mixed.map { Outline::Reference.new(path: _1.path, nesting: []) }])
      end
    end

    # The instance variables that a contract's reader reads and a checked
    # file writes, and the library's public writers of them that a checked
    # file calls, each with the first such file, from the root. Read on
    # every run, as the outlines are. A write counts unless Receivers shows
    # that it lands on no object of any reader of its variable, from the
    # booted app and the checked files: the builder of the shipped
    # contracts holds the library's own writes to the same rule. A method
    # that a library made for a value of the app names its variable with
    # that value, which the facts' expansions give.
    # @rbs checked: Array[String]
    # @rbs facts: Facts
    #: (Array[String], Facts) -> Hash[String, String]
    def written_variables(checked, facts)
      expanded = Contracts.expand(@contracts, facts.expansions)
      typed = expanded.flat_map(&:typed)
      readers = {} #: Hash[String, Array[String]]
      typed.each do |member|
        variable = member.reads || member.reaches
        (readers[variable] ||= []) << member.owner if variable
      end
      # A guard's reader keeps its value in a variable the same way.
      expanded.flat_map(&:guards).each { |guard| (kept = guard.kept) && (readers[kept] ||= []) << guard.owner }
      writers = (typed.flat_map(&:writers) + expanded.flat_map(&:answered).flat_map(&:overridden_by)).uniq
      return {} if readers.empty? && writers.empty?

      texts = checked.sort.to_h { [_1, File.read(File.join(@root, _1), encoding: "UTF-8")] }
      hierarchy = receivers(texts.values, facts) unless readers.empty?
      found = {} #: Hash[String, String]
      texts.each do |path, text|
        Outline.writes_on(text, readers.keys).each do |name, owner|
          next if found.key?(name)

          lands = owner.nil? || hierarchy.nil? || readers.fetch(name).any? { Receivers.shared?(hierarchy, _1, owner) }
          found[name] = path if lands
        end
        # Research (SIGFACTORY_TEST_SELF=1), on the condition TEST_SELF: in a
        # test file, a call with no receiver outside every class body runs on
        # the test, so it does not reach a library writer of a record.
        bare = !(ENV["SIGFACTORY_TEST_SELF"] == "1" && %w[spec test].include?(path.split("/").first))
        Outline.calls(text, writers, bare_outside: bare).each { found[_1] ||= path }
      end
      found
    end

    # What each module of the checked files can call on its self
    # (Outline.module_calls), over every file that opens it: nil for a
    # module one of them sends a name it does not spell.
    # @rbs checked: Array[String]
    #: (Array[String]) -> Hash[String, Array[String]?]
    def module_calls(checked)
      found = {} #: Hash[String, Array[String]?]
      checked.select { _1.end_with?(".rb") }.sort.each do |path|
        Outline.module_calls(File.read(File.join(@root, path), encoding: "UTF-8")).each do |name, names|
          before = found.fetch(name, [])
          found[name] = before && names && (before + names).uniq
        end
      end
      found
    end

    # The classes and modules of the app as the booted app and the checked
    # files say. The booted app's word stands for what it loaded; a class
    # only a checked file defines takes the superclass every file that
    # writes one agrees on. A class is closed where no checked file gives
    # it a superclass but Object or mixes a module into it from anywhere
    # (Outline.mixed), since then the app's code holds all of its
    # subclasses and mixins.
    # @rbs texts: Array[String]
    # @rbs facts: Facts
    #: (Array[String], Facts) -> Receivers::Hierarchy
    def receivers(texts, facts)
      root = ->(name) { %w[Object BasicObject].include?(name) ? nil : name }
      parents = {} #: Hash[String, String?]
      modules = Set.new #: Set[String]
      mixins = {} #: Hash[String, Array[String]]
      facts.namespaces.each do |space|
        if space.kind == "module"
          modules << space.name
        else
          parents[space.name] = root.(space.superclass)
        end
        mixins[space.name] = space.includes | space.prepends | space.extends
      end
      booted = parents.keys.to_set | modules
      outlines = texts.flat_map { Outline.of(_1, hooks: HOOKS) }
      names = booted | outlines.map(&:name)
      known = ->(name) { names.include?(name) }
      stated = {} #: Hash[String, Array[String?]]
      outlines.each do |outline|
        next if booted.include?(outline.name)

        if outline.kind == "module"
          modules << outline.name
        else
          (stated[outline.name] ||= []) << Signatures.parent_of(outline, known)&.then { root.(_1) }
        end
        mixins[outline.name] = (mixins.fetch(outline.name, []) | (outline.includes + outline.extends).map { Signatures.resolve(_1, known) })
      end
      stated.each do |name, written|
        named = written.compact.uniq
        parents[name] = named.first if named.size <= 1
      end
      mixed = texts.flat_map { Outline.mixed(_1) }.to_set
      closed = parents.keys.reject { mixed.include?(_1.split("::").last) }.to_set
      # Rails mixes the helpers into a view class of its own for each
      # controller and mailer, not into the controller, so a helper's write
      # lands on a view, and on a controller only where one mixes the
      # helper in itself.
      views = facts.views.to_set { "#{Templates::VIEWS}#{_1.owner}".delete_prefix("::") }
      facts.views.each do |view|
        name = "#{Templates::VIEWS}#{view.owner}".delete_prefix("::")
        mixins[name] = view.helpers.map { _1.delete_prefix("::") }
      end
      Receivers.hierarchy(parents:, modules:, mixins:, closed:, views:)
    end

    # The tag builder as the checked code calls it: an element method for
    # each name, which the skeleton leaves out where a signature declares
    # it. Rails answers each with tag_string(name, content, **options).
    TAG_BUILDER = "ActionView::Helpers::TagHelper::TagBuilder" #: String
    TAG_PARAMETERS = [
      Facts::Parameter.new(kind: "opt", name: "content"), Facts::Parameter.new(kind: "key", name: "escape"),
      Facts::Parameter.new(kind: "keyrest", name: "options"), Facts::Parameter.new(kind: "block", name: "block")
    ].freeze #: Array[Facts::Parameter]

    # The library method that writes the defs of helper_forwards.
    HELPER_METHOD = "AbstractController::Helpers::ClassMethods#helper_method" #: String

    # Each method that Rails' helper_method writes into a controller's or
    # a mailer's HelperMethods module, with the method it calls: the
    # module's def is `controller.send(:name, ...)`, so it returns what the
    # controller's method of the name returns. That holds where a shipped
    # contract that forwards helper_method stands; elsewhere each such
    # method is in the second hash, with why it is not followed.
    # @rbs facts: Facts
    #: (Facts) -> [Hash[[String, String], [String, String]], Hash[[String, String], String]]
    def helper_forwards(facts)
      found = {} #: Hash[[String, String], [String, String]]
      facts.views.each do |view|
        owner = view.owner.delete_prefix("::")
        helpers = facts.namespace("#{owner}::HelperMethods") or next
        names = helpers.defined_methods.reject { _1.singleton || helpers.gem_method?(_1) }.map(&:name).to_set
        view.helper_methods.each do |method|
          found[["::#{owner}::HelperMethods", method.name]] = ["::#{owner}", method.name] if names.include?(method.name)
        end
      end
      why = Contracts.unforwarded(@contracts, facts.bodies, HELPER_METHOD) or return [found, {}]
      [{}, found.transform_values { why }]
    end

    # The library method that writes the class methods of current_forwards.
    CURRENT_METHOD_ADDED = "ActiveSupport::CurrentAttributes::<<self#method_added" #: String

    # Each class method that Active Support writes on a subclass of
    # CurrentAttributes for an instance method the subclass's own files
    # define, with that instance method: the class method calls it once on
    # the class's instance and returns what it returns. That holds where a
    # shipped contract that forwards method_added stands; elsewhere each
    # such method is in the second hash, with why it is not followed. An
    # attribute's reader and writer are left out: attribute writes them,
    # and no contract reads its body.
    # @rbs facts: Facts
    #: (Facts) -> [Hash[[String, String], [String, String]], Hash[[String, String], String]]
    def current_forwards(facts)
      found = {} #: Hash[[String, String], [String, String]]
      facts.namespaces.each do |namespace|
        next unless namespace.kind == "class" && current_attributes?(facts, namespace)

        defined = namespace.defined_methods.reject { _1.singleton || _1.visibility != "public" || namespace.gem_method?(_1) }.map(&:name).to_set
        made = namespace.generated_methods.select(&:singleton).map(&:name)
        made.each { found[["::#{namespace.name}", _1]] = ["::#{namespace.name}", _1] if defined.include?(_1) }
      end
      return [found, {}] if found.empty?

      why = Contracts.unforwarded(@contracts, facts.bodies, CURRENT_METHOD_ADDED) or return [found, {}]
      [{}, found.transform_values { why }]
    end

    # Whether the class descends from CurrentAttributes, through the
    # superclasses the facts name.
    # @rbs facts: Facts
    # @rbs namespace: Facts::Namespace
    #: (Facts, Facts::Namespace) -> bool
    def current_attributes?(facts, namespace)
      seen = [] #: Array[String]
      below = namespace.name
      while (above = facts.namespace(below)&.superclass) && !seen.include?(above)
        return true if above == Signatures::CURRENT_ATTRIBUTES

        seen << above
        below = above
      end
      false
    end

    # The library method that writes the defs of a delegate line.
    DELEGATE = "Module#delegate" #: String
    # The classes and modules where Ruby looks for a method of nil.
    NIL_ANCESTORS = %w[NilClass Object Kernel BasicObject].freeze #: Array[String]

    # Each method of the names that nil answers, by the signatures the app
    # reads or by what a library defines on nil's classes: a delegate with
    # a nil target calls such a method on nil.
    # @rbs facts: Facts
    # @rbs declared: Declarations
    # @rbs names: Array[String]
    #: (Facts, Declarations, Array[String]) -> Set[String]
    def nil_answers(facts, declared, names)
      patched = facts.patches.select { NIL_ANCESTORS.include?(_1.name.delete_prefix("::")) }
      mixed = patched.flat_map { _1.includes + _1.prepends }.map { _1.delete_prefix("::") }
      names.select do |name|
        (NIL_ANCESTORS + mixed).any? { declared.answers?(_1, :instance, name) } ||
          patched.any? { |patch| (patch.defined_methods + patch.library_methods).any? { !_1.singleton && _1.name == name } }
      end.to_set
    end

    # The result type sigfactory writes for each reader of a model's
    # columns and singular associations, by owner and name, as Signatures
    # writes it: a belongs_to or has_one reads nil unless the database
    # holds the row to its target. A reader that a signature of the app's
    # declares, or that stays untyped, is left out.
    # @rbs facts: Facts
    # @rbs declared: Declarations
    #: (Facts, Declarations) -> Hash[[String, String], String]
    def written_readers(facts, declared)
      found = {} #: Hash[[String, String], String]
      facts.models.each do |model|
        owner = "::#{model.name}"
        model.attributes.each do |attribute|
          reads = attribute.reads or next
          next if reads == "untyped"

          found[[owner, attribute.name]] = Signatures.reads_nil?(attribute) ? Signatures.optional(reads) : Signatures.group(reads)
        end
        model.associations.each do |association|
          target = association.model
          next if association.collection || target.nil?

          found[[owner, association.name]] = association.held ? "::#{target}" : "::#{target}?"
        end
        found.reject! { |(name, method), _| name == owner && declared.answers?(model.name, :instance, method) }
      end
      found
    end

    # Whether the method is an element method the outlines add to the tag
    # builder (tag_builder), not one a file of the app defines: Rails
    # answers it, so it is no method of the app's to decide a result for.
    # @rbs facts: Facts
    # @rbs outlines: Array[Outline::Namespace]
    # @rbs method: Results::Method
    #: (Facts, Array[Outline::Namespace], Results::Method) -> bool
    def tag_element?(facts, outlines, method)
      return false unless method.owner == "::#{TAG_BUILDER}" && !method.singleton
      return false if facts.namespace(TAG_BUILDER)&.defined_methods&.any? { !_1.singleton && _1.name == method.name }

      outlines.any? { _1.name == TAG_BUILDER && _1.defined_methods.any? { |made| made.name == method.name && made.parameters.equal?(TAG_PARAMETERS) } }
    end

    # @rbs names: Array[String]
    #: (Array[String]) -> Outline::Namespace
    def tag_builder(names)
      Outline::Namespace.new(
        name: TAG_BUILDER, kind: "class", superclass: nil, includes: [], extends: [], constants: [], private_constants: [], record: nil, ran: [], tests: nil,
        defined_methods: names.map { Facts::Method.new(name: _1, singleton: false, visibility: "public", attribute_writer: false, parameters: TAG_PARAMETERS) }
      )
    end

    # Writes the signatures of the facts and the outlines, leaving out what
    # the declarations hold. sigfactory owns sig/sigfactory/, so a file there
    # that they no longer give is removed. Returns the paths it wrote or
    # removed; a file whose text is already right is left untouched.
    # @rbs facts: Facts
    # @rbs declared: Declarations
    # @rbs outlines: Array[Outline::Namespace]
    # @rbs decisions: Results::Decisions
    # @rbs written: Hash[String, String]
    # @rbs calls: Hash[String, Array[String]?]?
    #: (Facts, Declarations, ?Array[Outline::Namespace], ?Results::Decisions, ?written: Hash[String, String], ?calls: Hash[String, Array[String]?]?) -> Array[String]
    def write_signatures(facts, declared, outlines = [], decisions = Results::NONE, written: {}, calls: nil)
      wanted = Signatures.of(facts, declared, outlines, @contracts, decisions, written:, calls:, hypotheses: @hypotheses).transform_keys { File.join(SIGNATURES, _1) }
      touched = [] #: Array[String]
      wanted.each do |path, text|
        full = File.join(@root, path)
        next if File.file?(full) && File.read(full, encoding: "UTF-8") == text

        FileUtils.mkdir_p(File.dirname(full))
        File.write(full, text)
        touched << path
      end
      (written_signatures - wanted.keys).each do |path|
        File.delete(File.join(@root, path))
        touched << path
      end
      remove_empty_directories
      touched.sort
    end

    # The first signature file that differs from what the facts and the
    # outlines give, that is missing, or that they no longer give.
    # @rbs facts: Facts
    # @rbs declared: Declarations
    # @rbs outlines: Array[Outline::Namespace]
    # @rbs decisions: Results::Decisions
    # @rbs written: Hash[String, String]
    # @rbs calls: Hash[String, Array[String]?]?
    #: (Facts, Declarations, ?Array[Outline::Namespace], ?Results::Decisions, ?written: Hash[String, String], ?calls: Hash[String, Array[String]?]?) -> String?
    def stale_signature(facts, declared, outlines = [], decisions = Results::NONE, written: {}, calls: nil)
      wanted = Signatures.of(facts, declared, outlines, @contracts, decisions, written:, calls:).transform_keys { File.join(SIGNATURES, _1) }
      (wanted.keys | written_signatures).sort.find do |path|
        full = File.join(@root, path)
        !File.file?(full) || File.read(full, encoding: "UTF-8") != wanted[path]
      end
    end

    # The most rounds of writing and checking before sigfactory stops
    # looking for types that no longer change.
    ROUNDS = 12 #: Integer

    # The calls whose block Ruby runs once, in the module that the call
    # names: ActiveSupport::Concern#class_methods evaluates its block one
    # time in the concern's ClassMethods module, so a def written there has
    # one body, as a def in the module would.
    RUNS_ONCE = %w[ActiveSupport::Concern#class_methods].freeze #: Array[String]

    # What the rounds wrote, when the facts turn types from bodies on.
    Settled = Data.define(
      :decisions, #: Results::Decisions
      :rounds, #: Integer
      :touched, #: Array[String]
      :bounded #: bool
    )

    # Research, for the derivation of a gem: the instance variables that
    # code outside Ruby writes, from the JSON file SIGFACTORY_FOREIGN_IVARS
    # names ({"names" => {"@x" => place}, "all" => reason or null}). A C
    # extension writes them with rb_ivar_set, which the checker never
    # sees, so a type made of the Ruby writes alone would be too narrow.
    # The extension does not say on which class it writes, so a name
    # counts on every owner, and "all" (a write whose name the search
    # could not read) leaves every variable untyped.
    # @rbs variables: Array[Results::Variable]
    #: (Array[Results::Variable]) -> Array[Results::Variable]
    def foreign_writes(variables)
      path = ENV["SIGFACTORY_FOREIGN_IVARS"]
      return variables if path.nil? || path.empty?

      foreign = @foreign ||= begin
        data = JSON.parse(File.read(path, encoding: "UTF-8")) #: Hash[String, untyped]
        written = data["names"] || {} #: Hash[String, untyped]
        pair = [written.to_h { [_1.to_s, _2.to_s] }, data["all"]&.to_s] #: [Hash[String, String], String?]
        pair
      end
      names = foreign[0]
      all = foreign[1]
      variables.map do |variable|
        place = names[variable.name]
        reason = if all
                   "#{all}, so sigfactory leaves it untyped"
                 elsif place
                   "the gem's extension writes #{variable.name} at #{place}, which the checker does not read, so sigfactory leaves it untyped"
                 end
        reason && variable.type ? variable.with(type: nil, reason: reason) : variable
      end
    end

    # The checker reads no write of instance_variable_set, and the call may
    # be on any object, so a variable such a call names gets no type on any
    # class, and a call whose name the text does not give leaves every
    # variable untyped (Outline.variable_sets).
    # @rbs variables: Array[Results::Variable]
    # A call on self in a class's def (Outline.own_variable_sets) reaches
    # the class and the classes that share its objects (related) alone.
    # @rbs sets: [Hash[String, String], String?, Hash[[String, String], String]]
    # @rbs related: Hash[String, Array[String]]
    #: (Array[Results::Variable], [Hash[String, String], String?, Hash[[String, String], String]], ?Hash[String, Array[String]]) -> Array[Results::Variable]
    def self.set_writes(variables, sets, related = {})
      names, all, own = sets
      variables.map do |variable|
        family = [variable.owner, *related.fetch(variable.owner, [])]
        place = all || names[variable.name] || family.filter_map { own[[_1, variable.name]] }.first
        next variable unless place && variable.type

        what = all ? "a call at #{place} may write any instance variable by a name the text does not give" : "instance_variable_set at #{place} writes #{variable.name}"
        variable.with(type: nil, reason: "#{what} on an object the checker does not follow, so sigfactory leaves it untyped")
      end
    end

    # A module's def that a text mixes in where no static mixin says so
    # (Outline.dynamic_mixins) writes its variables on an object of any
    # class, so a variable such a module writes gets no type on any class.
    # A mixin whose module the text does not give counts every module.
    # @rbs variables: Array[Results::Variable]
    # @rbs assignments: Array[Results::Assignment]
    # @rbs mixins: Array[[String?, String]]
    # @rbs modules: Array[String]
    #: (Array[Results::Variable], Array[Results::Assignment], Array[[String?, String]], Array[String]) -> Array[Results::Variable]
    def self.mixed_writes(variables, assignments, mixins, modules)
      return variables if mixins.empty?

      within = modules.to_set
      reached = {} #: Hash[String, String]
      assignments.each do |write|
        owner = write.owner.to_s
        next if owner.empty?

        place = mixins.find do |name, _|
          name ? "::#{owner.delete_prefix("::")}".end_with?("::#{name.delete_prefix("::")}") : within.include?(owner)
        end&.last
        reached[write.name] ||= "#{owner} at #{place}" if place
      end
      variables.map do |variable|
        found = reached[variable.name]
        next variable unless found && variable.type

        variable.with(type: nil, reason: "#{found.sub(" at ", ", mixed in at ")}, writes #{variable.name} on an object no static mixin names, so sigfactory leaves it untyped")
      end
    end

    # Each variable the texts write by instance_variable_set, with the first
    # place, and the first place of a call that may write any variable.
    # @rbs texts: Hash[String, String]
    #: (Hash[String, String]) -> [Hash[String, String], String?, Hash[[String, String], String]]
    def self.variable_sets(texts)
      names = {} #: Hash[String, String]
      all = nil #: String?
      own = {} #: Hash[[String, String], String]
      texts.sort.each do |path, text|
        Outline.own_variable_sets(text).each { |owner, name, line, _| own[[owner, name]] ||= "#{path}:#{line}" }
        Outline.variable_sets(text).each do |name, line|
          place = "#{path}:#{line}"
          name ? names[name] ||= place : all ||= place
        end
      end
      # A class that a constant write may name may be another class, so its
      # writes on self count on every class.
      written = texts.values.flat_map { Outline.constant_writes(_1) }
      # A definition of instance_variable_set, by a def or another way, may
      # send the write elsewhere.
      redefined = ClosedWorld.may_define?(texts, "instance_variable_set")
      own.reject! do |(owner, name), place|
        next false unless redefined || written.include?(nil) || written.include?(owner.delete_prefix("::"))

        names[name] ||= place
        true
      end
      [names, all, own]
    end

    # Research, for the closed-world rule: each word of the app's files
    # whose calls the rounds do not weigh (templates, and code files the
    # check does not read), with the first path that holds it.
    # @rbs checked: Array[String]
    #: (Array[String]) -> Hash[String, String]
    def closed_world_unread(checked)
      @closed_world_unread ||= begin
        read = checked.to_set
        found = {} #: Hash[String, String]
        Dir.glob("**/*", File::FNM_DOTMATCH, base: @root).sort.each do |path|
          next if read.include?(path) || %w[.git .sigfactory node_modules tmp log vendor public coverage sig].include?(path.split("/").first)

          full = File.join(@root, path)
          next unless File.file?(full)
          next unless %w[.rb .erb .rake .haml .slim .jbuilder .builder .ru .rabl].include?(File.extname(path)) || File.basename(path) == "Rakefile" ||
                      (File.extname(path).empty? && %w[bin script exe].include?(path.split("/").first))

          File.read(full, encoding: "UTF-8").scrub.scan(/[a-z_][a-zA-Z0-9_]*[?!]?/) { |word| found[word.to_s] ||= path }
        end
        found
      end
    end

    # Writes the signatures and asks the checker what types it gives the
    # bodies of the app's own methods and the values written to their
    # instance variables, and the types every call passes to a private
    # method or to new, writes those, and asks again, until a round
    # changes nothing or ROUNDS have run. Each type is one the checker
    # accepted the code at over the signatures it read, so the code holds
    # it by construction. settled names the variables that every way into
    # their reads writes first. The decisions of the last run stand in
    # RESULTS with a key of what they depend on, the checked files among
    # them, so a run with nothing changed asks the checker nothing.
    # @rbs project: Project
    # @rbs facts: Facts
    # @rbs declared: Declarations
    # @rbs outlines: Array[Outline::Namespace]
    # @rbs settled: Array[[String, String]]
    #: (Project, Facts, Declarations, Array[Outline::Namespace], ?settled: Array[[String, String]]) -> Settled
    def settle(project, facts, declared, outlines, settled: [])
      # A plain project's type comments are its author's claims, which the
      # checker takes as given: the rounds read the text without them
      # (Asserted), so a body gives only the type its code gives.
      project.plain_inference(true) if plain?
      checked = project.checked_files.select { _1.end_with?(".rb") }
      key = results_key(facts, checked + project.dependency_signatures)
      writes = written_variables(project.checked_files, facts)
      calls = module_calls(project.checked_files)
      if (kept = decisions(key))
        return Settled.new(decisions: kept, rounds: 0, touched: write_signatures(facts, declared, outlines, kept, written: writes, calls:), bounded: false)
      end

      # Research (SIGFACTORY_UNSAVED_BODIES=1): the rounds read the code
      # that runs before a row is written as `sigfactory check` reads it,
      # with self a record that may not be saved, so a body that reads a
      # column there gives what the column holds before the save.
      project.unsaved_at(unsaved_notes(checked, facts)) if ENV["SIGFACTORY_UNSAVED_BODIES"] == "1"
      writer = Signatures::Writer.new(facts, declared, outlines, @contracts, written: writes, calls:)
      methods = writer.own_methods.reject { tag_element?(facts, outlines, _1) }
      takers = writer.own_parameters(templates: project.reads_templates?)
      names = checked.flat_map { |path| Parameters.names_in(path, File.read(File.join(@root, path), encoding: "UTF-8")) }
      modules = writer.own_modules
      related = writer.related_classes
      ancestors = writer.ancestor_classes
      # Research: the readers of the app's CurrentAttributes (CurrentAttributes).
      current = ENV["SIGFACTORY_CURRENT_ATTRIBUTES"] == "1" ? writer.current_attributes : [] #: Array[CurrentAttributes::Attribute]
      # A default is a value the reader gives with no write, and the rule
      # reads none: a class whose file names one keeps its readers open.
      defaults = checked.select { File.read(File.join(@root, _1), encoding: "UTF-8").match?(/^\s*attribute\b[^\n]*\bdefault:/) }
      hash_reads = (current.empty? ? checked.take(0) : checked).flat_map { CurrentAttributes.read_only_lines(_1, File.read(File.join(@root, _1), encoding: "UTF-8")) }
      current = current.map do |attribute|
        short = attribute.owner.delete_prefix("::")
        place = defaults.find { |path| Outline.of(File.read(File.join(@root, path), encoding: "UTF-8"), hooks: HOOKS).any? { _1.name == short } }
        place && !attribute.open ? attribute.with(open: "#{place} gives an attribute of #{short} a default") : attribute
      end
      attributes = checked.flat_map do |path|
        text = File.read(File.join(@root, path), encoding: "UTF-8")
        Outline.attribute_writers(text, hooks: HOOKS)
      end
      forwards, unforwarded = helper_forwards(facts)
      class_forwards, class_unforwarded = current_forwards(facts)
      delegations = checked.flat_map do |path|
        Outline.delegations(File.read(File.join(@root, path), encoding: "UTF-8"), hooks: HOOKS).map do |owner, name, method, to, allow_nil|
          Results::Delegation.new(owner:, name:, method:, to:, allow_nil:)
        end
      end
      undelegated = delegations.empty? ? nil : Contracts.unforwarded(@contracts, facts.bodies, DELEGATE)
      nil_methods = nil_answers(facts, declared, delegations.map(&:method).uniq)
      readers_written = written_readers(facts, declared)
      readers = checked.flat_map { |path| Outline.attribute_readers(File.read(File.join(@root, path), encoding: "UTF-8"), hooks: HOOKS) }
                       .to_h { |owner, name, variable| [[owner, name], variable] } #: Hash[[String, String], String]
      # Off by default until it is measured, with declared overrides
      # (SIGFACTORY_OVERRIDES_ALIASES=1): a method an alias makes returns
      # what the def it copies returns (Outline.aliases).
      aliases = {} #: Hash[[String, String, bool], String]
      if ENV["SIGFACTORY_OVERRIDES_ALIASES"] == "1"
        # One text settles which def an alias copies only where no other
        # text defines the alias's name or the copied name on the same
        # owner: the result decided for a name is the union of every def
        # of it, and which text Ruby loads last is not in the text.
        texts = checked.to_h { |path| [path, File.read(File.join(@root, path), encoding: "UTF-8")] }
        defined_in = Hash.new { |hash, key| hash[key] = [] } #: Hash[[String, String, bool], Array[String]]
        texts.each do |path, text|
          Outline.of(text, hooks: HOOKS).each do |namespace|
            namespace.defined_methods.each { |method| defined_in[["::#{namespace.name.delete_prefix("::")}", method.name, method.singleton]] |= [path] }
          end
        end
        # An alias in a class some text prepends to may copy the prepended
        # module's method (Outline.prepended).
        prepended = texts.each_value.flat_map { Outline.prepended(_1) }.to_set
        texts.each_value do |text|
          Outline.aliases(text, hooks: HOOKS).each do |owner, name, singleton, copied|
            next if prepended.include?(Outline::ANY_CLASS) || prepended.include?(owner.split("::").last.to_s)
            next if defined_in.fetch([owner, name, singleton], []).size > 1 || defined_in.fetch([owner, copied, singleton], []).size > 1

            aliases[[owner, name, singleton]] = copied
          end
        end
      end
      in_blocks = checked.flat_map { |path| Outline.block_defs(File.read(File.join(@root, path), encoding: "UTF-8"), once: RUNS_ONCE).map { "#{path}:#{_1}" } }
      # The checker keeps a local at the type of its first write past a
      # write it does not follow (Reassigned): the defs that read one stay
      # untyped, and so does a value written or passed on a line that reads
      # one, unless each round's types of the local's writes settle it.
      reassigned = checked.to_h { |path| [path, Reassigned.scan(File.read(File.join(@root, path), encoding: "UTF-8"))] }
      reads = checked.flat_map { |path| Outline.variable_reads(File.read(File.join(@root, path), encoding: "UTF-8")).map { |line, written, read| [path, line, written, read] } } #: Array[[String, Integer, String, String]]
      texts = checked.to_h { |path| [path, File.read(File.join(@root, path), encoding: "UTF-8")] }
      hierarchy = receivers(texts.values, facts)
      shadows = ClosedWorld.shadowed_calls(texts, hierarchy) if plain?
      # A def whose name the texts define again on its owner is not
      # evidence of what a call returns: Ruby keeps the last definition.
      redefined = ClosedWorld.replaceable_defs(texts)
      # Research: the static hypothesis (Redefined.places), for a plain
      # project, as a gem's derivation reads it. Every type of the run then
      # stands on it, so the signatures and the kept decisions say so.
      @hypotheses = []
      if plain? && ENV["SIGFACTORY_STATIC_HYPOTHESIS"] == "1"
        static = ClosedWorld.replaceable_defs(texts, static: true)
        @hypotheses = [STATIC_HYPOTHESIS] if static.size < redefined.size
        redefined = static
      end
      sets = Workspace.variable_sets(texts)
      mixins = texts.sort.flat_map { |path, text| Outline.dynamic_mixins(text).map { |name, line| [name, "#{path}:#{line}"] } } #: Array[[String?, String]]
      code = Assigned::Code.new(texts)
      # A variable an attribute reader hands out, or one the texts read by
      # reflection, may hold a collection that code outside changes.
      exposed = { CollectionFlow::ANY_OWNER => CollectionFlow.reflected(texts.values) } #: Hash[String, Set[String]]
      readers.each { |(owner, _), variable| (exposed[code.modules.key?(owner) ? CollectionFlow::ANY_OWNER : owner] ||= Set.new) << variable }
      collections = CollectionFlow.new(code, exposed, related, CollectionFlow.named(texts.values), CollectionFlow.held_hashes(texts.values).last)
      concerns = Assigned.concerns(code, facts.controllers, hierarchy)
      shapes = call_shapes(texts, facts)
      replaced = Replaced.writes(code, facts.controllers)
      lets = memoized(texts, facts)
      decisions = Results::NONE
      # What the last round saw, which the ledger reads its deps from.
      seen = nil #: [Array[Results::Result], Array[Parameters::Call], Array[Results::Assignment]]?
      touched = [] #: Array[String]
      rounds = 0
      core_hypotheses = {} #: Hash[String, Array[String]]
      bounded = false
      project.returning_nil(true)
      # A file whose target the switch did not reach answers nothing, so
      # its methods stay untyped rather than lose a nil.
      typed = checked - project.without_nil(checked)
      loop do
        changed = write_signatures(facts, declared, outlines, decisions, written: writes, calls:)
        touched |= changed
        project.reread_signatures(changed)
        literal_exits = Set.new #: Set[String]
        results = project.is_a?(ScarpProject) ? project.results(typed, literal_exits: literal_exits) : project.results(typed)
        # The same switch: an override of a method a signature declares
        # takes its body's type where the declaration's
        # result holds it (Results.fits?), so it reads what that result is.
        # The checker reads the project's own signature files only once it
        # has checked, so this waits for the first round's results.
        if rounds.zero? && ENV["SIGFACTORY_OVERRIDES_ALIASES"] == "1"
          methods = methods.map { |method| (library = method.library) ? method.with(bounds: project.declared_bounds(library, method.name, method.singleton)) : method }
        end
        results = results.map do |row|
          collections.defs.include?([row.path, row.line]) ? row.with(body: "untyped", input: "mutable array") : row
        end
        unfollowed, unfollowed_lines = unfollowed_locals(project, reassigned, typed, literal_exits)
        unfollowed_lines.merge(collections.lines)
        observed = project.calls(typed)
        results = shaped(results, shapes, observed) unless shapes.empty?
        reasons = redefined.dup
        unless lets.empty?
          rows, refused = let_results(project, lets)
          results += rows
          reasons = reasons.merge(refused)
        end
        results = results.map { reasons.key?([_1.path, _1.line]) ? _1.with(body: "untyped", input: nil) : _1 } unless reasons.empty?
        if shadows
          shadowed, affected = shadows.affected(results, observed)
          reasons = reasons.merge(shadowed)
          unfollowed_lines.merge(affected)
          results = results.map { reasons.key?([_1.path, _1.line]) ? _1.with(body: "untyped", input: nil) : _1 }
        end
        assignments = Replaced.applied(project.assignments(typed), replaced).map { unfollowed_lines.include?([_1.path, _1.line]) ? _1.with(type: "untyped") : _1 }
        reached = observed.map do |call|
          # An if keeps the block one value; `next call` made the checkers
          # read a break of the block type unsolved.
          if unfollowed_lines.include?([call.path, call.line])
            call.with(arguments: call.arguments.map { [_1[0], "untyped"] }, keywords: call.keywords.transform_values { "untyped" }, spread: call.spread && "untyped")
          else
            call
          end
        end
        reached = reached.map { collections.arguments(_1) }
        seen = [results, reached, assignments]
        unchecked = Parameters.words(project.failed.keys.select { checked.include?(_1) }.to_h { [_1, File.read(File.join(@root, _1), encoding: "UTF-8")] })
        rounds += 1
        written = assignments.map { [_1.owner.to_s, _1.name] }.uniq #: Array[[String, String]]
        concerns.each { |row| written << [row.owner, row.name] }
        known = written.select { |owner, name| !owner.empty? && writer.declares_variable?(owner.delete_prefix("::"), name) }
        variables = Results.variables(assignments, declared: known, modules: modules, settled: settled, related: related, attributes: attributes, reads: reads, before: decisions.variables, unchecked: unchecked,
                                      ancestors: ancestors, hosted: (hierarchy if ENV["SIGFACTORY_MODULE_VARIABLES"] == "1"), mixins: hierarchy)
        variables = Results.with_concerns(variables, assignments, concerns, hierarchy, known, attributes:, unchecked:, ancestors:, reads:, before: decisions.variables)
        # A view's variable takes its controllers' types, so the writes the
        # checker does not see withhold the controllers' rows first.
        variables = Workspace.set_writes(variables, sets, related)
        variables += view_variables(texts, facts, variables, assignments)
        variables = foreign_writes(variables)
        variables = Workspace.set_writes(variables, sets, related)
        variables = Workspace.mixed_writes(variables, assignments, mixins, modules)
        found = Results::Decisions.new(
          methods: Results.decide(methods, results, in_blocks: in_blocks, unfollowed: unfollowed, readers: readers, variables: variables, forwards: forwards, unforwarded: unforwarded,
                                   class_forwards: class_forwards, class_unforwarded: class_unforwarded,
                                   delegations: delegations, undelegated: undelegated, nil_answers: nil_methods, written: readers_written, aliases: aliases) +
                   CurrentAttributes.decide(current, reached, names, unchecked, read_only: hash_reads),
          variables: variables,
          parameters: Parameters.decide(takers, reached, names, unchecked: unchecked, arity: ENV["SIGFACTORY_SEND_ARITY"] == "1",
                                                                     new_shape: ENV["SIGFACTORY_NEW_SHAPE"] == "1") +
                      (@closed_world ? Parameters.decide_public(writer.own_publics, reached, names, closed_world_unread(checked).merge(unchecked)) : [])
        )
        unless reasons.empty?
          withheld = {} #: Hash[[String, String, bool], String]
          results.each do |row|
            why = reasons.fetch([row.path, row.line], nil)
            withheld[[row.owner.to_s, row.name, row.singleton]] = why if why
          end
          found = found.with(methods: found.methods.map do |row|
            why = withheld.fetch([row.owner, row.name, row.singleton], nil)
            why ? row.with(type: nil, reason: why, pure: false) : row
          end)
        end
        if Results.settled?(decisions, found)
          decisions = decisions.with(variables: Results.explain_concerns(decisions.variables, assignments, concerns))
          if ENV["SIGFACTORY_CORE_IVAR"] == "1"
            decisions = decisions.with(
              variables: CoreIvar.gate(
                decisions.variables,
                texts,
                rails_generated: CoreIvar.rails_generated(facts),
                site_types: CoreIvar.site_types(assignments),
                used_hypotheses: core_hypotheses
              )
            )
          end
          break
        end

        if rounds == ROUNDS
          # The types that still moved are not ones the checker accepted
          # the code at, so only the ones two rounds agree on stand.
          decisions = unsettled(decisions, found)
          touched |= write_signatures(facts, declared, outlines, decisions, written: writes, calls:)
          bounded = true
          break
        end
        decisions = found
      end
      write_decisions(key, decisions)
      write_ledger(decisions, seen, texts, readers, delegations, aliases, core_hypotheses) if seen && ENV["SIGFACTORY_LEDGER"] == "1"
      Settled.new(decisions: decisions, rounds: rounds, touched: touched.sort, bounded: bounded)
    ensure
      project.returning_nil(false)
      project.plain_inference(false) if plain?
    end

    # The defs that read a local the checker does not follow, as
    # "path:line", and the lines around its reads, by path: each local of
    # Reassigned's, but those whose writes the checker typed at the type of
    # the first one, in a def it reports nothing in. The diagnostics are
    # asked for only in the files that hold such a local.
    # @rbs project: Project | ScarpProject
    # @rbs reassigned: Hash[String, Reassigned::Found]
    # @rbs typed: Array[String]
    # @rbs literal_exits: Set[String]
    #: (Project | ScarpProject, Hash[String, Reassigned::Found], Array[String], Set[String]) -> [Array[String], Set[[String, Integer]]]
    def unfollowed_locals(project, reassigned, typed, literal_exits)
      found = reassigned.select { |path, each| typed.include?(path) && !each.checks.empty? }
      none = {} #: Hash[[Integer, Integer], Reassigned::LocalWrite]
      by_path = {} #: Hash[String, Hash[[Integer, Integer], Reassigned::LocalWrite]]
      project.local_writes(found.keys).each { (by_path[_1.path] ||= {})[[_1.line, _1.column]] = _1 } unless found.empty?
      candidates = found.to_h { |path, each| [path, Reassigned.followed(each.checks, by_path.fetch(path, none), Set.new)] }.reject { _2.empty? }
      reported = {} #: Hash[String, Set[Integer]]
      project.diagnostics(candidates.keys).each { |diagnostic, _| (reported[diagnostic.path] ||= Set.new) << diagnostic.line } unless candidates.empty?
      kept = candidates.to_h { |path, checks| [path, Reassigned.followed(checks, by_path.fetch(path, none), reported.fetch(path, Set.new)).to_set] }
      defs = [] #: Array[String]
      lines = Set.new #: Set[[String, Integer]]
      reassigned.each do |path, each|
        open = each.checks.reject { kept.fetch(path, Set.new).include?(_1) }
        defs.concat(open.map { "#{path}:#{_1.line}" }.uniq)
        open.each { |check| check.lines.each { lines << [path, _1] } }
      end
      # A local whose write the checker typed while a part of the value is
      # untyped carries the smaller type to every read (Reassigned.loose).
      places = {} #: Hash[String, Set[[Integer, Integer]]]
      project.local_writes(typed).each { (places[_1.path] ||= Set.new) << [_1.line, _1.column] if _1.loose }
      places.each do |path, at|
        held = Reassigned.loose(File.read(File.join(@root, path), encoding: "UTF-8"), at)
        # A proven terminal literal does not take its type from the loose
        # local. Keep every call and ivar hold, and every earlier hold.
        defs.concat(held.defs.map { "#{path}:#{_1}" }.reject { literal_exits.include?(_1) })
        held.lines.each { lines << [path, _1] }
      end
      [defs.uniq, lines]
    end

    # The variables of the view classes: what the controllers that render
    # a template wrote before each render. A controller hands its
    # variables to its view through view_assigns, and the view sets them
    # on itself through assign, so they stand only where the shipped
    # contract that reads those bodies stands in the app.
    # @rbs texts: Hash[String, String]
    # @rbs facts: Facts
    # @rbs variables: Array[Results::Variable]
    # @rbs assignments: Array[Results::Assignment]
    #: (Hash[String, String], Facts, Array[Results::Variable], Array[Results::Assignment]) -> Array[Results::Variable]
    def view_variables(texts, facts, variables, assignments)
      return [] if facts.templates.none?(&:code) || Contracts.unrendered(@contracts, facts.bodies, Templates::RENDER)

      ViewVariables.decide(texts, facts, Templates.viewed(facts, @contracts), variables, assignments)
    end

    # The decisions RESULTS holds for the key, nil when it holds none or
    # holds them for other inputs.
    # @rbs key: String
    #: (String) -> Results::Decisions?
    def decisions(key)
      path = File.join(@root, RESULTS)
      return nil unless File.file?(path)

      found = JSON.parse(File.read(path, encoding: "UTF-8"))
      return nil unless found.is_a?(Hash) && found["key"] == key

      @hypotheses = found.fetch("hypotheses", []).map(&:to_s)
      Results::Decisions.new(
        methods: found.fetch("methods").map do
          Results::Decision.new(owner: _1.fetch("owner"), name: _1.fetch("name"), singleton: _1.fetch("singleton"), type: _1["type"], reason: _1["reason"], pure: _1["pure"] == true)
        end,
        variables: found.fetch("variables").map { Results::Variable.new(owner: _1.fetch("owner"), name: _1.fetch("name"), type: _1["type"], reason: _1["reason"]) },
        parameters: found.fetch("parameters").map do
          Parameters::Decision.new(owner: _1.fetch("owner"), method: _1.fetch("method"), parameter: _1.fetch("parameter"), type: _1["type"], reason: _1["reason"])
        end
      )
    rescue JSON::ParserError, KeyError, NoMethodError, TypeError
      nil
    end

    # The lines where the checker reads self as a record that may not be
    # saved, by path, as Project#unsaved_at takes them.
    # @rbs checked: Array[String]
    # @rbs facts: Facts
    #: (Array[String], Facts) -> Hash[String, Hash[Integer, String]]
    def unsaved_notes(checked, facts)
      files = checked.to_h { [_1, File.read(File.join(@root, _1), encoding: "UTF-8")] }
      notes, = Unsaved.notes(files, Unsaved.reached(files, facts.models))
      notes.group_by(&:path).transform_values { |rows| rows.to_h { [_1.line, Signatures.unsaved(_1.owner.delete_prefix("::"))] } }
    end

    # The research switches, each off unless set, that change what the
    # rounds decide. test/workspace_switches_test.rb holds every
    # `ENV["SIGFACTORY_..."]` of lib to this list, so a new switch cannot
    # leave a kept decision of the other setting in place.
    # The name a type that stands on the static hypothesis carries, in the
    # signatures (`%a{hypothesis: H_static}`) and in the kept decisions.
    STATIC_HYPOTHESIS = "H_static" #: String

    KEYED_SWITCHES = %w[
      SIGFACTORY_ATTRIBUTE_WRITER SIGFACTORY_CALL_SHAPES SIGFACTORY_CLASS_METHODS SIGFACTORY_CLOSED_WORLD SIGFACTORY_CORE_CHECKER SIGFACTORY_CORE_HYPOTHESES SIGFACTORY_CORE_IVAR SIGFACTORY_CURRENT_ATTRIBUTES SIGFACTORY_FOREIGN_IVARS
      SIGFACTORY_HELPER_RENDERS SIGFACTORY_INDEX_WRITE_VALUE SIGFACTORY_LAST_STATEMENT SIGFACTORY_LEDGER SIGFACTORY_LITERAL_EXIT SIGFACTORY_MODULE_VARIABLES SIGFACTORY_NEW_SHAPE SIGFACTORY_OVERRIDES_ALIASES
      SIGFACTORY_PERMITTED_PARAMS SIGFACTORY_RELATION_READS SIGFACTORY_RENDER_CALLERS SIGFACTORY_RESPOND_TO SIGFACTORY_SEND_ARITY SIGFACTORY_STATIC_HYPOTHESIS SIGFACTORY_TEST_SELF
      SIGFACTORY_UNSAVED_BODIES SIGFACTORY_UNSAVED_TO_PARAM
    ].freeze #: Array[String]

    # The switches whose value names a file the rounds read.
    FILE_SWITCHES = %w[SIGFACTORY_FOREIGN_IVARS].freeze #: Array[String]

    # The key of the decisions: what the signatures are written from, the
    # app's own signature files, the Steepfile and the collection's lock,
    # which say what the library signatures declare, every checked file,
    # and sigfactory's own code.
    # The memoized helpers of the checked spec files (Outline.lets), each
    # with its path, where tests are checked: what the method of each
    # returns is what its block gives, where a shipped contract that
    # forwards let stands in the app (rspec-core's bodies are read in the
    # child that requires the test helper), and the reason it stays untyped
    # where not.
    # @rbs texts: Hash[String, String]
    # @rbs facts: Facts
    #: (Hash[String, String], Facts) -> Array[[String, String, String, Integer, String?]]
    def memoized(texts, facts)
      return [] unless facts.check_tests

      found = texts.sort.flat_map do |path, text|
        Outline.lets(text, path: path, hooks: HOOKS).map { |owner, name, line, refused| [path, owner, name, line, refused] } #: Array[[String, String, String, Integer, String?]]
      end
      return found if found.empty?

      why = Contracts.unforwarded(@contracts, (facts.test_libraries || []).flat_map(&:group_bodies), Specs::LET)
      # A module prepended to every group answers ahead of each group's
      # own lets, wherever the configuration is written.
      prepending = texts.keys.sort.find { Outline.prepends_to_groups?(texts.fetch(_1)) }
      why ||= "#{prepending} may prepend a module to every group" if prepending
      # A file of the tests that adds lets where the text does not settle
      # which group they reach may reach any group.
      why ||= texts.keys.sort.lazy.select { _1.start_with?("spec/", "test/") }
                   .filter_map { Outline.adds_lets(texts.fetch(_1), path: _1) }.first
      lines = found.map { [_1[0], _1[3]] }.tally
      found.map do |path, owner, name, line, refused|
        # Two calls on one line share the place a reason is keyed by.
        refused ||= "another memoized helper is called on line #{line} too" if lines.fetch([path, line]) > 1
        [path, owner, name, line, why || refused] #: [String, String, String, Integer, String?]
      end
    end

    # The checker's value of each memoized helper's block as a result of
    # the method the helper defines, and the reasons, keyed by path and
    # line, of the ones that stay untyped.
    # @rbs project: Project | ScarpProject
    # @rbs lets: Array[[String, String, String, Integer, String?]]
    #: (Project | ScarpProject, Array[[String, String, String, Integer, String?]]) -> [Array[Results::Result], Hash[[String, Integer], String]]
    def let_results(project, lets)
      wanted = lets.reject { _1[4] }.map(&:first).uniq
      none = {} #: Hash[[String, Integer], Array[Results::Result]]
      blocks = wanted.empty? ? none : project.block_results(wanted, Outline::MEMOIZED).group_by { [_1.path, _1.line] }
      refused = {} #: Hash[[String, Integer], String]
      nothing = [] #: Array[String]
      rows = lets.map do |path, owner, name, line, why|
        found = blocks.fetch([path, line], [])
        why ||= "the checker read no block of it at line #{line}" unless found.one?
        refused[[path, line]] = "#{why}, so sigfactory leaves its result untyped" if why
        row = found.first
        if row && !why
          row.with(owner: owner, name: name)
        else
          Results::Result.new(path: path, line: line, owner: owner, name: name, singleton: false, body: "untyped", body_text: nil, returns: nothing, input: nil, built: false)
        end
      end
      [rows, refused]
    end

    # The member a contract types whose standing lets the call shapes of
    # CallShapes give their type: permit's result is what both shapes end in.
    SHAPED_MEMBER = ["ActionController::Parameters", "permit"].freeze #: [String, String]
    SHAPED_TYPE = "::ActionController::Parameters"

    # The defs of the checked files whose one exit is a call shape, keyed by
    # path and line, where SIGFACTORY_CALL_SHAPES=1 and a shipped contract
    # that types permit stands in the app.
    # @rbs texts: Hash[String, String]
    # @rbs facts: Facts
    #: (Hash[String, String], Facts) -> Hash[[String, Integer], CallShapes::Found]
    def call_shapes(texts, facts)
      return {} unless ENV["SIGFACTORY_CALL_SHAPES"] == "1"

      typing = @contracts.select { |contract| contract.typed.any? { [_1.owner, _1.name] == SHAPED_MEMBER } }
      return {} unless Contracts.standing(typing, facts.bodies).any?(&:stands?)

      found = {} #: Hash[[String, Integer], CallShapes::Found]
      texts.each do |path, text|
        next unless path.end_with?(".rb")

        CallShapes.scan(text).each { found[[path, _1.line]] = _1 }
      end
      found
    end

    # A body the checker left untyped takes the shape's type where every
    # call the checker saw at the shape's start has a Parameters receiver.
    # @rbs results: Array[Results::Result]
    # @rbs shapes: Hash[[String, Integer], CallShapes::Found]
    # @rbs calls: Array[Parameters::Call]
    #: (Array[Results::Result], Hash[[String, Integer], CallShapes::Found], Array[Parameters::Call]) -> Array[Results::Result]
    def shaped(results, shapes, calls)
      starts = calls.group_by { [_1.path, _1.line, _1.name] }
      results.map do |result|
        found = shapes.fetch([result.path, result.line], nil)
        next result unless found && result.body == "untyped" && result.returns.empty?

        seen = starts.fetch([result.path, found.call, found.name], [])
        next result unless !seen.empty? && seen.all? { _1.receiver_type == SHAPED_TYPE }

        result.with(body: SHAPED_TYPE, input: nil)
      end
    end

    # @rbs facts: Facts
    # @rbs checked: Array[String]
    #: (Facts, Array[String]) -> String
    def results_key(facts, checked)
      digest = Digest::SHA256.new
      # Every research switch the rounds read changes what they decide, so
      # each one keys the decisions with its value, and a file a switch
      # names with what the file holds.
      KEYED_SWITCHES.each do |name|
        value = ENV[name]
        next if value.nil? || value.empty?

        digest << name << "=" << value << "\0"
        digest << File.read(value, mode: "rb") << "\0" if FILE_SWITCHES.include?(name) && File.file?(value)
      end
      digest << JSON.generate(facts.to_h) << "\0"
      own = Dir.glob("**/*.rb", base: File.dirname(__FILE__)).sort.map { File.join(File.dirname(__FILE__), _1) }
      files = [*Declarations.app_files(@root), Init::STEEPFILE, "rbs_collection.lock.yaml", *checked].uniq
      files.each { |path| digest << path << "\0" << (File.file?(File.join(@root, path)) ? File.read(File.join(@root, path), mode: "rb") : "") << "\0" }
      own.each { |path| digest << File.read(path, mode: "rb") << "\0" }
      digest.hexdigest
    end

    # Takes away RESULTS, for an app that turned types from bodies off.
    #: () -> void
    def forget_decisions
      path = File.join(@root, RESULTS)
      File.delete(path) if File.file?(path)
    end

    private

    # @rbs key: String
    # @rbs decisions: Results::Decisions
    #: (String, Results::Decisions) -> void
    def write_decisions(key, decisions)
      path = File.join(@root, RESULTS)
      FileUtils.mkdir_p(File.dirname(path))
      text = JSON.pretty_generate({ key: key, methods: decisions.methods.map { |decision| decision.pure ? decision.to_h : decision.to_h.except(:pure) }, variables: decisions.variables.map(&:to_h),
                                    parameters: decisions.parameters.map(&:to_h), hypotheses: @hypotheses })
      File.write(path, "#{text}\n")
    end

    # The ledger of the settled decisions, from what the last round saw.
    # The hypotheses of a library's method are the shipped contract that
    # types it and the sentences that contract assumes, as `sigfactory
    # assumed` prints them and `Sigfactory.does_not_hold` withdraws them.
    # The switch is keyed, so a kept result is read back only where a run
    # with it on wrote the ledger beside it.
    # @rbs decisions: Results::Decisions
    # @rbs seen: [Array[Results::Result], Array[Parameters::Call], Array[Results::Assignment]]
    # @rbs texts: Hash[String, String]
    # @rbs readers: Hash[[String, String], String]
    # @rbs delegations: Array[Results::Delegation]
    # @rbs aliases: Hash[[String, String, bool], String]
    # @rbs core_hypotheses: Hash[String, Array[String]]
    #: (Results::Decisions, [Array[Results::Result], Array[Parameters::Call], Array[Results::Assignment]], Hash[String, String], Hash[[String, String], String], Array[Results::Delegation], Hash[[String, String, bool], String], ?Hash[String, Array[String]]) -> void
    def write_ledger(decisions, seen, texts, readers, delegations, aliases, core_hypotheses = {})
      hypotheses = Hash.new { |hash, key| hash[key] = [] } #: Hash[String, Array[String]]
      @contracts.each do |contract|
        contract.typed.each do |member|
          hypotheses["::#{member.owner.delete_prefix("::")}##{member.name}"] |= ["contract:#{contract.name}", *contract.assumed.map { "assumed:#{_1}" }]
        end
      end
      core_hypotheses.each { |key, hyps| hypotheses[key] |= hyps }
      results, calls, assignments = seen
      rows = Ledger.rows(decisions:, results:, calls:, assignments:, texts:, readers:, delegations:, aliases:, hypotheses:)
      File.write(File.join(@root, LEDGER), Ledger.tsv(rows))
      File.write(File.join(@root, LEDGER_ROOTS), Ledger.roots_tsv(Ledger.roots(rows)))
    end

    # The decisions two rounds agree on; each other one stays untyped,
    # with the reason.
    # @rbs before: Results::Decisions
    # @rbs after: Results::Decisions
    #: (Results::Decisions, Results::Decisions) -> Results::Decisions
    def unsettled(before, after)
      reason = "its type still changed after #{ROUNDS} rounds of writing and checking, so sigfactory leaves it untyped"
      kept = before.methods.to_set
      held = before.variables.to_set
      taken = before.parameters.to_set
      Results::Decisions.new(
        methods: after.methods.map { kept.include?(_1) ? _1 : _1.with(type: nil, reason: reason) },
        variables: after.variables.map { held.include?(_1) ? _1 : _1.with(type: nil, reason: reason) },
        parameters: after.parameters.map { taken.include?(_1) ? _1 : _1.with(type: nil, reason: reason) }
      )
    end

    #: () -> Array[String]
    def written_signatures
      Dir.glob("**/*", base: File.join(@root, SIGNATURES)).map { File.join(SIGNATURES, _1) }.select { File.file?(File.join(@root, _1)) }
    end

    #: () -> void
    def remove_empty_directories
      Dir.glob("**/", base: File.join(@root, SIGNATURES)).sort_by { -_1.size }.each do |directory|
        full = File.join(@root, SIGNATURES, directory)
        Dir.rmdir(full) if Dir.empty?(full)
      end
    end

    # The app boots with its own bundle, not with the one sigfactory runs in:
    # the environment from before Bundler, less the Gemfile it may name,
    # since the app's bin/rails names its own. The rest of what the person
    # set stays, such as BUNDLE_PATH, where the app's gems are.
    # @rbs [T] &block: () -> T
    #: [T] () { () -> T } -> T
    def unbundled(&block)
      return block.call unless defined?(Bundler)

      Bundler.with_original_env do
        ENV.delete("BUNDLE_GEMFILE")
        ENV.delete("BUNDLE_LOCKFILE")
        block.call
      end
    end
  end
end

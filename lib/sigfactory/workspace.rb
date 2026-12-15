# frozen_string_literal: true
# rbs_inline: enabled

require "fileutils"
require "json"
require "open3"
require "rbconfig"
require_relative "baseline"
require_relative "contracts"
require_relative "declarations"
require_relative "facts"
require_relative "false_signatures"
require_relative "inputs"
require_relative "outline"
require_relative "signatures"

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

    # @rbs root: String
    # @rbs contracts: Array[Contracts::Contract]
    def initialize(root, contracts: Contracts.shipped) #: void
      @root = File.expand_path(root)
      @contracts = contracts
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
    #: (FalseSignatures::Claims, ?Array[String]?, ?Array[Facts::Reference]?, ?Array[String]) -> Facts
    def reflect(claims, declared = nil, referenced = nil, read = [])
      reason = unbootable
      raise BootFailed.new(reason, "") if reason

      rails = File.join(@root, "bin/rails")
      FileUtils.mkdir_p(File.join(@root, ".sigfactory"))
      scratch = File.join(@root, ".sigfactory", "facts.#{Process.pid}.json")
      request = File.join(@root, ".sigfactory", "request.#{Process.pid}.json")
      begin
        libraries = ({ asked: Signatures::STANDARD_LIBRARIES.sort, read: read.sort } if declared)
        bodies = Contracts.asked(@contracts).map(&:to_h)
        typed = Contracts.typed(@contracts).map { |owner, name| { owner: owner, name: name } }
        File.write(request, JSON.generate({ answers: claims.request.transform_values(&:to_h), declared: declared, referenced: referenced&.map(&:to_h), libraries: libraries,
                                            bodies: (bodies unless bodies.empty?), typed_methods: (typed unless typed.empty?) }),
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

    # Why sigfactory cannot boot an app here, nil when it can try.
    #: () -> String?
    def unbootable
      "there is no bin/rails in #{@root}; run sigfactory from the app's root" unless File.file?(File.join(@root, "bin/rails"))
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
      claims = declared.claims
      names = (declared.names if libraries)
      current = facts
      referenced = (unknown_references(checked, declared) if libraries)
      asked = current&.referenced
      unasked = referenced && (asked.nil? || !(referenced - asked).empty?)
      known = current&.libraries
      unread = libraries && (known.nil? || known.read != (known.loaded & reading) || !(Signatures::STANDARD_LIBRARIES - known.asked).empty?)
      return reflect(claims, names, referenced, reading) if current.nil? || other_ruby?(current) || (libraries && current.outside.nil?) || unasked || unread || claims.unanswered(current.answers) || Contracts.unanswered?(@contracts, current.bodies, current.typed_methods)

      inputs = current.inputs.reread(@root)
      changes = inputs.changes_since(current.inputs)
      return current if changes.empty?
      return reflect(claims, names, referenced, reading) unless changes.all? { Inputs.signature_only?(_1) }

      refreshed = current.with(inputs: inputs, answers: claims.kept(current.answers))
      File.write(File.join(@root, FACTS), refreshed.to_json)
      refreshed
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
    # can be written only where the signatures know them.
    # @rbs checked: Array[String]
    # @rbs declared: Declarations
    #: (Array[String], Declarations) -> Array[Facts::Reference]
    def unknown_references(checked, declared)
      sources = checked.select { _1.end_with?(".rb") }.sort.map { File.read(File.join(@root, _1), encoding: "UTF-8") }
      outlined = sources.flat_map { Outline.of(_1, hooks: HOOKS).map(&:name) }.uniq
      defined = Set.new(outlined)
      known = ->(name) { defined.include?(name) || declared.declared?(name) } #: ^(String) -> bool
      written = sources.flat_map { Outline.references(_1) }.uniq.filter_map do |reference|
        next if known.call(Signatures.resolve(reference, known).delete_prefix("::"))

        Facts::Reference.new(path: reference.path, nesting: reference.nesting)
      end
      none = [] #: Array[String]
      named = Signatures::LIBRARY_CLASSES.reject { declared.declared?(_1) }.map { Facts::Reference.new(path: _1, nesting: none) }
      opened = outlined.reject { declared.declared?(_1) }.map { Facts::Reference.new(path: "::#{_1}", nesting: none) }
      typed = Contracts.names(@contracts.flat_map(&:typed)).reject { declared.declared?(_1) }.map { Facts::Reference.new(path: "::#{_1}", nesting: none) }
      (written + named + opened + typed).uniq.sort_by { [_1.path, _1.nesting] }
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
    # Of a file the app loads, only the private constants are read: Ruby
    # lists none of them to Reflect, and the rest Reflect read from Ruby.
    # @rbs facts: Facts
    # @rbs checked: Array[String]
    #: (Facts, Array[String]) -> Array[Outline::Namespace]
    def outlines(facts, checked)
      tags = [] #: Array[String]
      found = checked.sort.flat_map do |path|
        text = File.read(File.join(@root, path), encoding: "UTF-8")
        tags.concat(Outline.tags(text))
        if !facts.inputs.autoloaded?(path) || facts.unloaded.include?(path)
          Outline.of(text, hooks: HOOKS)
        elsif text.include?("private_constant")
          Outline.of(text, hooks: HOOKS).filter_map do |found|
            next if found.private_constants.empty? || facts.namespace(found.name).nil?

            found.with(superclass: nil, includes: [], extends: [], constants: [], defined_methods: [], record: nil)
          end
        else
          []
        end
      end
      tags.empty? ? found : [*found, tag_builder(tags.uniq.sort)]
    end

    # The tag builder as the checked code calls it: an element method for
    # each name, which the skeleton leaves out where a signature declares
    # it. Rails answers each with tag_string(name, content, **options).
    TAG_BUILDER = "ActionView::Helpers::TagHelper::TagBuilder" #: String
    TAG_PARAMETERS = [
      Facts::Parameter.new(kind: "opt", name: "content"), Facts::Parameter.new(kind: "key", name: "escape"),
      Facts::Parameter.new(kind: "keyrest", name: "options"), Facts::Parameter.new(kind: "block", name: "block")
    ].freeze #: Array[Facts::Parameter]

    # @rbs names: Array[String]
    #: (Array[String]) -> Outline::Namespace
    def tag_builder(names)
      Outline::Namespace.new(
        name: TAG_BUILDER, kind: "class", superclass: nil, includes: [], extends: [], constants: [], private_constants: [], record: nil,
        defined_methods: names.map { Facts::Method.new(name: _1, singleton: false, visibility: "public", parameters: TAG_PARAMETERS) }
      )
    end

    # Writes the signatures of the facts and the outlines, leaving out what
    # the declarations hold. sigfactory owns sig/sigfactory/, so a file there
    # that they no longer give is removed. Returns the paths it wrote or
    # removed; a file whose text is already right is left untouched.
    # @rbs facts: Facts
    # @rbs declared: Declarations
    # @rbs outlines: Array[Outline::Namespace]
    #: (Facts, Declarations, ?Array[Outline::Namespace]) -> Array[String]
    def write_signatures(facts, declared, outlines = [])
      wanted = Signatures.of(facts, declared, outlines, @contracts).transform_keys { File.join(SIGNATURES, _1) }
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
    #: (Facts, Declarations, ?Array[Outline::Namespace]) -> String?
    def stale_signature(facts, declared, outlines = [])
      wanted = Signatures.of(facts, declared, outlines, @contracts).transform_keys { File.join(SIGNATURES, _1) }
      (wanted.keys | written_signatures).sort.find do |path|
        full = File.join(@root, path)
        !File.file?(full) || File.read(full, encoding: "UTF-8") != wanted[path]
      end
    end

    private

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

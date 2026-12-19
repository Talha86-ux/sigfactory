# frozen_string_literal: true
# rbs_inline: enabled

require "digest"
require "fileutils"
require "json"
require "optparse"
require_relative "assigned"
require_relative "changed_reads"
require_relative "guarded"
require_relative "guards"
require_relative "init"
require_relative "workspace"
require_relative "project"
require_relative "scarp_project"
require_relative "unsaved"

module Sigfactory
  # The sigfactory command, run from the app root. It prints to the given IOs
  # and returns the exit status.
  class CLI
    USAGE = <<~TEXT #: String
      usage: sigfactory init
             sigfactory facts [--json]
             sigfactory rbs
             sigfactory check [--json | --format json] [--frozen] [--no-baseline] [PATH ...]
             sigfactory baseline
             sigfactory unchecked [--json] [PATH ...]
             sigfactory untyped [--json] [--all | --roots]
             sigfactory assumed [--json] [PATH ...]
             sigfactory templates DIR
             sigfactory checked [--frozen] DIR
    TEXT

    # @rbs @out: IO
    # @rbs @err: IO
    # @rbs @workspace: Workspace
    # @rbs @guards: Array[Guards::Guard]?
    # @rbs @pure_results: Array[String]?
    # @rbs @unanswered: Hash[String, String]

    # A signature file sigfactory writes: what reads? and libraries ask about.
    SIGNATURE = File.join(Workspace::SIGNATURES, "x.rbs") #: String

    # @rbs stdout: IO
    # @rbs stderr: IO
    # @rbs root: String
    # @rbs contracts: Array[Contracts::Contract]
    def initialize(stdout: $stdout, stderr: $stderr, root: Dir.pwd, contracts: Contracts.shipped) #: void
      @out = stdout
      @err = stderr
      @workspace = Workspace.new(root, contracts: contracts)
      # The files a project that answered for another one raised on.
      @unanswered = {}
    end

    # @rbs argv: Array[String]
    #: (Array[String]) -> Integer
    def run(argv)
      command, *args = argv
      options = { json: false, frozen: false, baseline: true, all: false } #: Hash[Symbol, bool]
      parser = OptionParser.new
      parser.on("--format FORMAT", %w[json]) { options[:json] = true } if command == "check"
      parser.on("--json") { options[:json] = true } if %w[facts check unchecked untyped assumed].include?(command)
      parser.on("--all") { options[:all] = true } if command == "untyped"
      parser.on("--roots") { options[:roots] = true } if command == "untyped"
      parser.on("--frozen") { options[:frozen] = true } if %w[check checked].include?(command)
      parser.on("--no-baseline") { options[:baseline] = false } if command == "check"
      paths = parser.parse(args)
      return usage unless paths.empty? || %w[check unchecked assumed].include?(command) || (%w[templates checked].include?(command) && paths.size == 1)

      case command
      when "init" then init
      when "facts" then facts(json: options.fetch(:json))
      when "rbs" then rbs
      when "check" then check(paths, json: options.fetch(:json), frozen: options.fetch(:frozen), baseline: options.fetch(:baseline))
      when "baseline" then baseline
      when "unchecked" then unchecked(paths, json: options.fetch(:json))
      when "untyped"
        return usage if options[:roots] && options[:all]

        options[:roots] ? roots(json: options.fetch(:json)) : untyped(json: options.fetch(:json), all: options.fetch(:all))
      when "assumed" then assumed(paths, json: options.fetch(:json))
      when "templates" then templates(paths.fetch(0), compiled: true)
      when "checked" then templates(paths.fetch(0), compiled: false, frozen: options.fetch(:frozen))
      else usage
      end
    rescue OptionParser::ParseError => e
      @err.puts "sigfactory: #{e.message}"
      usage
    rescue Workspace::BootFailed => e
      @err.puts e.output unless e.output.empty?
      @err.puts "sigfactory: #{e.message}"
      1
    rescue Facts::Invalid => e
      @err.puts "sigfactory: the facts the app gave cannot be read: #{e.message}"
      1
    rescue Declarations::Invalid => e
      @err.puts "sigfactory: #{e.message}"
      1
    rescue Baseline::Invalid => e
      @err.puts "sigfactory: #{Workspace::BASELINE} cannot be read (#{e.message}); run sigfactory baseline"
      2
    rescue Project::NoSteepfile => e
      @err.puts "sigfactory: #{e.message}"
      2
    rescue RBS::EnvironmentLoader::UnknownLibraryError => e
      # A gem that ships its own signatures is found through the bundle
      # sigfactory runs in, so another bundle than the app's lacks it.
      @err.puts "sigfactory: #{e.message}; run sigfactory in the app's bundle, with bundle exec sigfactory"
      2
    rescue Project::LibraryConflict => e
      @err.puts "sigfactory: #{e.message}"
      2
    rescue ScarpProject::Failed => e
      @err.puts "sigfactory: scarp could not check the app: #{e.message}"
      2
    end

    private

    #: () -> Integer
    def usage
      @err.print USAGE
      2
    end

    # @rbs json: bool
    #: (json: bool) -> Integer
    def facts(json:)
      # The request needs the app's own signature files alone, so facts
      # needs no Steepfile. With one and its collection, the libraries it
      # names say which classes and modules outside the app's code have no
      # signature, and the facts describe those.
      project, declared = library_declarations
      facts = if project && declared
                read = @workspace.reflect(declared.claims, declared.names, @workspace.unknown_references(project.checked_files, declared), standard_libraries(project),
                                           checked: project.checked_files)
                # The app is read again with the libraries it says it can
                # call declared and the tests it checks, as fresh_facts would.
                if !read_as(project, read)
                  read
                else
                  declared = declarations(project)
                  @workspace.reflect(declared.claims, declared.names, @workspace.unknown_references(project.checked_files, declared), standard_libraries(project),
                                           checked: project.checked_files)
                end
              else
                @workspace.reflect(Declarations.read(@workspace.root, []).claims)
              end
      @out.print facts.to_json if json
      @err.puts "sigfactory: wrote #{Workspace::FACTS} (#{facts.models.size} models)" unless json
      0
    end

    #: () -> Integer
    def rbs
      project = Project.open(@workspace.root)
      declared, facts = declared_facts(project)
      touched, _, said = write_signatures(project, facts, declared, outlines(project, facts))
      touched.each do |path|
        @out.puts "#{File.file?(File.join(@workspace.root, path)) ? "wrote" : "removed"} #{path}"
      end
      said.each { @out.puts _1 }
      0
    end

    # Writes the signatures, and, where config/sigfactory.rb turns types
    # from bodies on, runs the rounds that type the app's own methods and
    # instance variables. Returns the paths written or removed, the
    # decisions the signatures hold, and the lines that say what the
    # rounds did.
    # @rbs project: Project
    # @rbs facts: Facts
    # @rbs declared: Declarations
    # @rbs sources: Array[Outline::Namespace]
    #: (Project, Facts, Declarations, Array[Outline::Namespace]) -> [Array[String], Results::Decisions, Array[String]]
    def write_signatures(project, facts, declared, sources)
      unless facts.types_from_bodies
        @workspace.forget_decisions
        return [@workspace.write_signatures(facts, declared, sources, written: written(project, facts), calls: @workspace.module_calls(project.checked_files)), Results::NONE, []]
      end

      known, self_of, instance_of = Signatures.known(facts, declared, sources, @workspace.contracts)
      project.implementing(known, self_of, instance_of)
      unsaved_code(project, facts)
      settled = Assigned.variables(ruby_texts(project), facts.controllers, plain: facts.read_from == "text", models: facts.models.map(&:name)).select(&:settled?).map { [_1.owner, _1.name] } #: Array[[String, String]]
      answering = project.answering_results
      done = @workspace.settle(answering, facts, declared, sources, settled: settled)
      said = [] #: Array[String]
      unless done.rounds.zero?
        methods = done.decisions.methods.count(&:type)
        variables = done.decisions.variables.count(&:type)
        parameters = done.decisions.parameters.count(&:type)
        said << "typed #{count(methods, "method")} and #{count(variables, "instance variable")} from their bodies, " \
                "and #{count(parameters, "parameter")} from their calls, in #{count(done.rounds, "round")}"
        said << "the types still changed after #{Workspace::ROUNDS} rounds; the ones that changed in the last round stay untyped" if done.bounded
      end
      answering.failed.sort.each { |path, raised| said << unanswered(path, raised) }
      [done.touched, done.decisions, said]
    end

    # The project and the declarations with the libraries the Steepfile
    # names, nil when there is no Steepfile or its collection is not
    # installed.
    #: () -> [Project, Declarations]?
    def library_declarations
      return nil unless File.file?(File.join(@workspace.root, Init::STEEPFILE))

      project = Project.open(@workspace.root)
      return nil if project.missing_collection

      read_as(project, @workspace.facts)
      [project, declarations(project)]
    end

    # What the project's signatures declare and the app's facts, each read
    # with what the other says of the standard libraries: the facts name
    # the ones the app can call, the project reads their signatures, and
    # the app is asked with those declared. The facts as written name them
    # before any boot, so only the first read of an app with no RBS
    # collection, and the one after its libraries changed, boots it twice.
    # @rbs project: Project
    #: (Project) -> [Declarations, Facts]
    def declared_facts(project)
      read_as(project, @workspace.facts)
      declared = declarations(project)
      facts = fresh_facts(project, declared)
      return [declared, facts] unless read_as(project, facts)

      declared = declarations(project)
      [declared, fresh_facts(project, declared)]
    end

    # Reads the project as the facts say: with the standard libraries the
    # app can call, and with its tests where check_tests is on. Whether that
    # changed what the project reads, so facts read before it may not hold.
    # @rbs project: Project
    # @rbs facts: Facts?
    #: (Project, Facts?) -> bool
    def read_as(project, facts)
      added = project.added_libraries
      project.reading(facts&.libraries&.loaded || [])
      tests = project.checking_tests(facts&.check_tests || false, apart: facts&.test_patches&.any? || false)
      db = project.checking_db(facts&.check_db || false)
      scripts = project.checking_scripts(facts&.check_scripts || false, tasks: facts&.check_tasks || false, config: facts&.check_config || false)
      # The signatures declare RakeFiles::MAIN only where Reflect saw what
      # Rake extends main with.
      project.raking(!(facts&.rake_files&.extends || []).empty?)
      project.added_libraries != added || tests || db || scripts
    end

    # @rbs project: Project
    # @rbs declared: Declarations
    #: (Project, Declarations) -> Facts
    def fresh_facts(project, declared)
      facts = @workspace.fresh_facts(declared, libraries: project.missing_collection.nil?, checked: project.checked_files, reading: standard_libraries(project))
      # The second read of declared_facts reads the Rake files' facts.
      project.raking(!(facts.rake_files&.extends || []).empty?)
      @workspace.with_checked(facts, project.checked_files, declared)
    end

    # The standard libraries of RBS's whose signatures the project reads.
    # @rbs project: Project
    #: (Project) -> Array[String]
    def standard_libraries(project) = project.read_libraries(Signatures::STANDARD_LIBRARIES.sort)

    # What the signatures outside sig/sigfactory/ declare, read before
    # anything is written, so a file that does not parse stops sigfactory.
    # @rbs project: Project
    #: (Project) -> Declarations
    def declarations(project)
      Declarations.read(@workspace.root, project.libraries(SIGNATURE), cache: File.join(@workspace.root, Workspace::CACHE))
    end

    # The classes and modules of the code the Steepfile checks and the
    # autoloaders do not load.
    # @rbs project: Project
    # @rbs facts: Facts
    #: (Project, Facts) -> Array[Outline::Namespace]
    def outlines(project, facts) = @workspace.outlines(facts, project.checked_files)

    # The variables that a contract's reader reads and the checked code
    # writes, each with a file that writes it. The facts name the
    # variables of a method a library made for one of the app's values.
    # @rbs project: Project
    # @rbs facts: Facts
    #: (Project, Facts) -> Hash[String, String]
    def written(project, facts) = @workspace.written_variables(project.checked_files, facts)

    # Type checks the app and prints what the shelf does not hold. With
    # paths, the shelf is judged for those files only: the run cannot know
    # whether an entry of another file still occurs. After the count, it
    # says how many reads passed because their method was taken to run on
    # a saved record. That takes a second check, so it comes last, and
    # JSON output, which carries no count, goes without it.
    # @rbs paths: Array[String]
    # @rbs json: bool
    # @rbs frozen: bool
    # @rbs baseline: bool
    #: (Array[String], json: bool, frozen: bool, baseline: bool) -> Integer
    def check(paths, json:, frozen:, baseline:)
      # Read first, so a shelf that cannot be read stops sigfactory before
      # the type check.
      shelf = (@workspace.baseline if baseline)
      prepared = prepare(frozen: frozen) or return 2
      project, facts, denied, unsaved = prepared
      unless project.reads?(SIGNATURE)
        @err.puts "sigfactory: the Steepfile reads no signature in #{Workspace::SIGNATURES}; add signature \"#{Workspace::SIGNATURES}\" to a target"
      end
      wanted = paths.map { @workspace.relative(_1) }
      checked = project.diagnostics(wanted, untyped: !shelf.nil?)
      reads = NilReads.new(explained(checked, facts, denied + changed_reads(project, facts, wanted), unsaved, wanted))
      found = reads.firsts
      result = shelf&.apply(found, paths: wanted.empty? ? nil : wanted) || Baseline::Result.new(printed: found, hidden: 0, stale: 0)
      report(result, json: json, shelf: !shelf.nil?, reads: reads)
      unless json
        taken = taken_as_saved(project, facts, unsaved, wanted, checked.map(&:first)).size
        @err.puts "sigfactory: took #{taken == 1 ? "1 read as a read" : "#{taken} reads as reads"} of a saved record; sigfactory assumed lists them" if taken.positive?
        @unanswered.sort.each { |path, raised| @err.puts "sigfactory: #{unanswered(path, raised)}" }
      end
      return 2 if frozen && result.stale.positive?

      result.printed.empty? ? 0 : 1
    end

    # Puts every diagnostic sigfactory did not rewrite on the shelf, and prints
    # what the shelf leaves out, as the next check will. A shelf written
    # while the Steepfile reads none of sigfactory's signatures would hold
    # what those signatures explain, so sigfactory refuses to write it.
    #: () -> Integer
    def baseline
      prepared = prepare(frozen: false) or return 2
      project, facts, denied, unsaved = prepared
      unless project.reads?(SIGNATURE)
        @err.puts "sigfactory: the Steepfile reads no signature in #{Workspace::SIGNATURES}, so the baseline would hold what sigfactory explains; add signature \"#{Workspace::SIGNATURES}\" to a target"
        return 2
      end
      wrote, result = shelve(project, facts, denied, unsaved)
      @err.puts "sigfactory: #{wrote ? "wrote #{Workspace::BASELINE}" : "#{Workspace::BASELINE} is up to date"}"
      report(result, json: false, shelf: true)
      0
    end

    # Writes the shelf of a whole check, and says whether it wrote.
    # @rbs project: Project
    # @rbs facts: Facts
    # @rbs denied: Array[Diagnostic]
    # @rbs unsaved: Array[Unsaved::Note]
    #: (Project, Facts, Array[Diagnostic], Array[Unsaved::Note]) -> [bool, Baseline::Result]
    def shelve(project, facts, denied, unsaved)
      found = NilReads.new(diagnose(project, facts, denied, unsaved, [], untyped: true)).firsts
      shelf = Baseline.of(found)
      [@workspace.write_baseline(shelf), shelf.apply(found)]
    end

    # Prints a check's diagnostics, then on stderr a stale shelf and the
    # count.
    # @rbs result: Baseline::Result
    # @rbs json: bool
    # @rbs shelf: bool
    # @rbs reads: NilReads?
    #: (Baseline::Result, json: bool, shelf: bool, ?reads: NilReads?) -> void
    def report(result, json:, shelf:, reads: nil)
      if json && reads
        reads.entries(result.printed).each { @out.puts JSON.generate(_1) }
      else
        result.printed.each { @out.puts(reads ? reads.line(_1) : _1.to_s) }
      end
      # Written out first, so where both go to one place the count follows
      # the diagnostics it counts.
      @out.flush
      if result.stale.positive?
        @err.puts "sigfactory: #{Workspace::BASELINE} holds #{count(result.stale, "diagnostic")} that no longer #{result.stale == 1 ? "occurs" : "occur"}; run sigfactory baseline"
      end
      @err.puts summary(result, shelf: shelf) unless json
    end

    # Takes an app from nothing to its first check. Each step looks at what
    # is there and does only what is missing, so a second run writes
    # nothing and says so. A file sigfactory does not own is never changed.
    # It writes no rbs_collection.yaml and installs no collection: the
    # signatures of the gems come from the booted app. An app that has a
    # collection keeps it, and installing it stays the app's to do, since
    # that reaches the network and init does not.
    #: () -> Integer
    def init
      # Asked first, so a run in the wrong directory writes nothing there.
      if (reason = @workspace.unbootable)
        @err.puts "sigfactory: #{reason}"
        return 1
      end

      root = @workspace.root
      checked = Init::CHECKED.select { File.directory?(File.join(root, _1)) }
      wrote_steepfile = write_once(Init::STEEPFILE) { Init.steepfile(checked) }
      project = Project.open(root)
      reads = project.reads?(SIGNATURE)
      @out.puts(
        if wrote_steepfile then "wrote #{Init::STEEPFILE}"
        elsif reads then "#{Init::STEEPFILE} is already there"
        else %(#{Init::STEEPFILE} reads no signature in #{Workspace::SIGNATURES}; add this line to a target: signature "#{Workspace::SIGNATURES}")
        end
      )
      # Only an app that has a collection of its own can miss it.
      missing = project.missing_collection
      @err.puts "sigfactory: #{missing}; run bundle exec rbs collection install, then sigfactory baseline" if missing

      before = text_of(Workspace::FACTS)
      read_as(project, @workspace.facts)
      declared = declarations(project)
      facts = fresh_facts(project, declared)
      # The config is an input of the facts, and so are the standard
      # libraries they were read with. The facts are read again below, once
      # both are settled, so a first init boots the app twice and no more.
      @out.puts(write_once(Init::CONFIG) { Init.config(facts.unknown_attribute_types, plain: facts.read_from == "text") } ? "wrote #{Init::CONFIG}" : "#{Init::CONFIG} is already there")
      # Which standard libraries the app can call, and which it leans on
      # beyond what its collection locks, is known once the app is read. A
      # Steepfile sigfactory wrote just now is sigfactory's to finish, so
      # plain Steep reads what sigfactory reads. One the app had stays as it
      # is: sigfactory reads the libraries the app can call all the same,
      # and sigfactory untyped names the ones a collection leaves out.
      read_as(project, facts)
      libraries = missing.nil? ? (project.added_libraries | Signatures.standard_libraries(facts, declared)).sort : [] #: Array[String]
      if wrote_steepfile && !libraries.empty?
        File.write(File.join(root, Init::STEEPFILE), Init.steepfile(checked, libraries))
        @out.puts "added library #{libraries.map(&:inspect).join(", ")} to #{Init::STEEPFILE}"
        project = Project.open(root)
      elsif !project.added_libraries.empty?
        @out.puts "#{Init::STEEPFILE} does not name every standard library the app can call; sigfactory reads them all the same. " \
                  "For plain Steep, add this line to a target: library #{project.added_libraries.map(&:inspect).join(", ")}"
      end
      declared, facts = declared_facts(project)
      @out.puts(facts.to_json == before ? "#{Workspace::FACTS} is up to date" : "wrote #{Workspace::FACTS} (#{count(facts.models.size, "model")})")
      sources = outlines(project, facts)
      touched, _, said = write_signatures(project, facts, declared, sources)
      said.each { @out.puts _1 }
      known, self_of, instance_of = Signatures.known(facts, declared, sources, @workspace.contracts)
      project.implementing(known, self_of, instance_of)
      unsaved = unsaved_code(project, facts)
      denied = denied_claims(declared, facts, sources)
      written = touched.count { File.file?(File.join(root, _1)) }
      removed = touched.size - written
      @out.puts(
        if touched.empty? then "#{Workspace::SIGNATURES} is up to date"
        else "wrote #{count(written, "file")} in #{Workspace::SIGNATURES}#{removed.positive? ? ", removed #{removed}" : ""}"
        end
      )

      blocked = missing || (reads ? nil : "the Steepfile reads no signature in #{Workspace::SIGNATURES}")
      if blocked
        @out.puts "skipped #{Workspace::BASELINE}: #{blocked}; once that is fixed, run sigfactory baseline"
      elsif (shelf = @workspace.baseline)
        @out.puts "#{Workspace::BASELINE} is already there"
        report(shelf.apply(NilReads.new(diagnose(project, facts, denied, unsaved, [], untyped: true)).firsts), json: false, shelf: true)
      else
        _, result = shelve(project, facts, denied, unsaved)
        @out.puts "wrote #{Workspace::BASELINE}"
        report(result, json: false, shelf: true)
      end

      commit = [Init::STEEPFILE, Init::CONFIG, ".sigfactory/", "#{Workspace::SIGNATURES}/"]
      @out.puts
      @out.puts "Commit #{listed(commit.select { File.exist?(File.join(root, _1)) })}."
      @out.puts "From here, sigfactory check prints what is new since the baseline, and sigfactory unchecked lists the query calls sigfactory could not check."
      blocked ? 1 : 0
    end

    # What the text of a plain project does not settle, by the class or
    # module it is written in, or by its file at the top: no booted app
    # says what such code defines, as it does for an app's own code.
    # @rbs project: Project
    # @rbs facts: Facts
    #: (Project, Facts) -> Array[[String, Facts::Untyped]]
    def unsettled(project, facts)
      return [] unless facts.read_from == "text"

      project.checked_files.select { _1.end_with?(".rb") }.sort.flat_map do |path|
        Outline.unsettled(text_of(path) || "", hooks: Workspace::HOOKS).map do |line, owner, subject, reason|
          [owner || path, Facts::Untyped.new(subject: "#{subject} (#{path}:#{line})", reason: reason, fix: nil, library: nil)]
        end
      end
    end

    # Writes a file of the app's when there is none, and says whether it
    # wrote.
    # @rbs path: String
    # @rbs &text: () -> String
    #: (String) { () -> String } -> bool
    def write_once(path, &text)
      full = File.join(@workspace.root, path)
      return false if File.exist?(full)

      FileUtils.mkdir_p(File.dirname(full))
      File.write(full, text.call)
      true
    end

    # The text of a file of the app's, nil when there is none.
    # @rbs path: String
    #: (String) -> String?
    def text_of(path)
      full = File.join(@workspace.root, path)
      File.file?(full) ? File.read(full, encoding: "UTF-8") : nil
    end

    # @rbs items: Array[String]
    #: (Array[String]) -> String
    def listed(items)
      return items.join(" and ") if items.size < 3

      "#{items[0...-1].to_a.join(", ")}, and #{items.last}"
    end

    # The query calls sigfactory could not check and why, and how many of all
    # of them it checks.
    # @rbs paths: Array[String]
    # @rbs json: bool
    #: (Array[String], json: bool) -> Integer
    def unchecked(paths, json:)
      prepared = prepare(frozen: false) or return 2
      project, facts, = prepared
      report = Unchecked.of(project.queries(paths.map { @workspace.relative(_1) }), facts)
      report.entries.each { @out.puts(json ? JSON.generate(_1.to_h) : _1.to_s) }
      @err.puts report.summary
      0
    end

    # What a check let pass on something it took for granted and cannot
    # show. First what the contracts sigfactory ships take for granted,
    # each with a method whose type the app gets from one, such as that a
    # controller runs inside a request. Then each read in a method of a
    # model that the check took to run on a saved record, as the check
    # would print it without that. Nothing fails on these: any method can
    # be called on a record from `new`, and most never are.
    # @rbs paths: Array[String]
    # @rbs json: bool
    #: (Array[String], json: bool) -> Integer
    def assumed(paths, json:)
      prepared = prepare(frozen: false) or return 2
      project, facts, _, unsaved, declared, sources = prepared
      contracts = Signatures.assumed(facts, declared, sources, @workspace.contracts, written: written(project, facts))
      contracts.each { |method, sentence| @out.puts(json ? JSON.generate({ method: method, assumed: sentence }) : "#{method}: #{sentence}") }
      wanted = paths.map { @workspace.relative(_1) }
      taken = taken_as_saved(project, facts, unsaved, wanted, project.diagnostics(wanted).map(&:first))
      taken.each { @out.puts(json ? JSON.generate(_1.to_h) : "#{_1.path}:#{_1.line}:#{_1.column}: #{_1.message}") }
      @err.puts "#{count(contracts.size, "assumption")} of the types sigfactory ships" unless contracts.empty?
      @err.puts "#{count(taken.size, "read")} taken as #{taken.size == 1 ? "a read" : "reads"} of a saved record"
      0
    end

    # Writes the texts the checker reads in place of the app's files into
    # the folder, as a rename tool reads them: templates.json lists each
    # template with the compiled Ruby file the handler made of it, whose
    # line N is the template's line N, or with the reason it has none, and
    # forwards the methods a view declares in place of its owner's
    # (helper_method), so a call that reaches one reaches those; it lists
    # under `noted` each Ruby file of the app that the checker reads with
    # notes (Implements and the notes of the check), with a digest of the
    # file and of the text, which keeps every line and column of the file
    # and adds only comments; calls.json is the checker's calls over those
    # texts, read with the signatures check reads. A tool that runs the
    # checker on the plain files reads none of the notes, so without the
    # noted texts it cannot see the calls only they resolve.
    # The templates command writes the compiled templates whatever
    # config/sigfactory.rb says; the checked command writes them only where
    # it turns them on, as check reads them. It reads the app again first,
    # so after a rename writes a file it is the command the tool runs to
    # write the texts again. It writes the folder whole, and refuses a
    # folder that holds something else.
    # @rbs dir: String
    # @rbs compiled: bool
    # @rbs frozen: bool
    #: (String, compiled: bool, ?frozen: bool) -> Integer
    def templates(dir, compiled:, frozen: false)
      folder = File.expand_path(dir, @workspace.root)
      root = File.expand_path(@workspace.root)
      if root == folder || root.start_with?("#{folder}/")
        @err.puts "sigfactory: #{dir} holds the app; name a folder of its own"
        return 2
      end
      if File.exist?(folder) && !(File.directory?(folder) && (Dir.empty?(folder) || File.file?(File.join(folder, COMPILED))))
        @err.puts "sigfactory: #{dir} holds files that are not compiled templates; name an empty folder or one this command wrote"
        return 2
      end

      prepared = prepare(frozen:) or return 1
      project, facts, _, _, declared, sources = prepared
      reads = compiled || facts.check_templates ? Templates.read(facts, @workspace.contracts) : [] #: Array[Templates::Read]
      routes = compiled || facts.check_templates ? Templates.routes(facts) : [] #: Array[Templates::Read]
      listed_routes = compiled || facts.check_templates ? facts.routes : [] #: Array[Facts::Route]
      unseen = listed_routes.filter_map do |route|
        reason = route.reason or next
        { "path" => route.path, "line" => route.line, "controllers" => [route.controller], "reason" => reason }.compact
      end
      route_entries = routes.map { { "path" => _1.path, "compiled" => "#{_1.path}.rb" } }
      all = reads + routes
      project.templating(all)
      project.reread
      noted = noted_texts(project)
      files = project.call_files(all.map(&:checked).sort + noted.keys)
      files.each { |file| file["path"] = File.join(NOTED, file.fetch("path")) if noted.key?(file.fetch("path")) }
      files.each { |file| file["path"] = file.fetch("path").delete_prefix(Templates::ROUTES) }
      files.sort_by! { _1.fetch("path") }
      listed = compiled || facts.check_templates ? Templates.viewed(facts, @workspace.contracts) : [] #: Array[Facts::Template]
      entries = listed.sort_by(&:path).map do |template|
        entry = { "path" => template.path, "handler" => template.handler, "default_render" => template.default_render } #: Hash[String, untyped]
        template.code ? entry.merge("compiled" => "#{template.path}.rb") : entry.merge("reason" => template.unread || "the handler gave no Ruby")
      end
      FileUtils.rm_rf(folder)
      FileUtils.mkdir_p(folder)
      # A tool running the checker on the plain files needs the same
      # libraries and test folders, even where the app never wrote them,
      # and every other Ruby file of the app, so that it sees every call.
      File.write(File.join(folder, "Steepfile"), project.steepfile_for_renames) unless compiled
      all.each do |read|
        path = File.join(folder, read.checked.delete_prefix(Templates::ROUTES))
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, read.text)
      end
      noted_entries = noted.map do |path, (original, text)|
        written = File.join(folder, NOTED, path)
        FileUtils.mkdir_p(File.dirname(written))
        File.write(written, text)
        { "path" => path, "text" => File.join(NOTED, path), "original" => Digest::SHA256.hexdigest(original), "digest" => Digest::SHA256.hexdigest(text) }
      end
      forwards = Signatures::Writer.new(facts, declared, sources, @workspace.contracts).view_forwards
      manifest = { "version" => 1, "templates" => entries, "routes" => route_entries, "unsettled_routes" => unseen, "forwards" => forwards, "noted" => noted_entries }
      File.write(File.join(folder, COMPILED), "#{JSON.pretty_generate(manifest)}\n")
      File.write(File.join(folder, "calls.json"), "#{JSON.generate({ "version" => 1, "files" => files })}\n")
      @out.puts "wrote #{reads.size} compiled templates, #{entries.size - reads.size} unread, and #{count(noted.size, "noted file")} to #{dir}"
      0
    end

    # The folder of the noted texts, in the folder the templates command
    # writes.
    NOTED = "noted" #: String

    # Each checked Ruby file whose text the checker reads with notes, with
    # the file as it is and that text.
    # @rbs project: Project
    #: (Project) -> Hash[String, [String, String]]
    def noted_texts(project)
      noted = {} #: Hash[String, [String, String]]
      project.checked_files.select { _1.end_with?(".rb") }.each do |path|
        original = File.read(File.join(@workspace.root, path), encoding: "UTF-8")
        text = project.source(path)
        noted[path] = [original, text] unless text == original
      end
      noted

    end

    # The list of a folder of compiled templates, which marks a folder the
    # templates command wrote.
    COMPILED = "templates.json" #: String

    # The project, the facts its signatures were written from, and what
    # the app's own signature files claim that the app denies, and the
    # lines of the code that runs before a model's row is written, which
    # the project then reads as such. The facts are the committed ones when frozen,
    # which must match what they were written from, and otherwise the
    # app's, with the signatures brought up to date. nil when frozen and
    # the committed files are stale.
    # @rbs frozen: bool
    #: (frozen: bool) -> [Project, Facts, Array[Diagnostic], Array[Unsaved::Note], Declarations, Array[Outline::Namespace]]?
    def prepare(frozen:)
      project = Project.open(@workspace.root)
      # Without the collection no Rails signature loads, and the checker
      # stops on every file without saying why.
      if (missing = project.missing_collection)
        @err.puts "sigfactory: #{missing}; run bundle exec rbs collection install"
        return nil
      end
      if frozen
        # The committed facts name the standard libraries the signatures
        # were written with.
        read_as(project, @workspace.facts)
        declared = declarations(project)
        # The names a run reads from the checked files are part of the
        # facts the decisions were kept for, as fresh_facts gives them.
        facts = frozen_facts(declared.claims)&.then { @workspace.with_checked(_1, project.checked_files, declared) }
      else
        declared, facts = declared_facts(project)
      end
      return nil unless facts

      sources = outlines(project, facts)
      if frozen
        decisions = facts.types_from_bodies ? @workspace.decisions(@workspace.results_key(facts, project.checked_files.select { _1.end_with?(".rb") })) : Results::NONE
        unless decisions
          @err.puts "sigfactory: #{Workspace::RESULTS} does not match the checked code; run sigfactory rbs"
          return nil
        end
        if (stale = @workspace.stale_signature(facts, declared, sources, decisions, written: written(project, facts), calls: @workspace.module_calls(project.checked_files)))
          @err.puts "sigfactory: #{stale} does not match #{Workspace::FACTS}; run sigfactory rbs"
          return nil
        end
      else
        _, decisions, = write_signatures(project, facts, declared, sources)
      end
      # A method the rounds decide pure, such as a delegate to a reader,
      # is written pure, and changes nothing.
      @pure_results = decisions.methods.select { _1.pure && _1.type && !_1.singleton }.map { "#{_1.owner}##{_1.name}" }
      known, self_of, instance_of = Signatures.known(facts, declared, sources, @workspace.contracts)
      project.implementing(known, self_of, instance_of)
      # config/sigfactory.rb turns the templates on; until then the checker
      # reads none of them, and a check prints what it printed before.
      project.templating(Templates.read(facts, @workspace.contracts) + Templates.routes(facts)) if facts.check_templates
      unsaved = unsaved_code(project, facts)
      guarded, = guarded_code(project, facts, declared, sources, unsaved)
      held_code(project, facts, decisions, unsaved, guarded, declared, sources)
      [project, facts, denied_claims(declared, facts, sources), unsaved, declared, sources]
    end

    # Give the checker a narrower type only where it holds for every
    # read in the def. Other annotations keep their lines.
    # @rbs project: Project
    # @rbs facts: Facts
    # @rbs decisions: Results::Decisions
    # @rbs unsaved: Array[Unsaved::Note]
    # @rbs guarded: Array[Guards::Note]
    # @rbs declared: Declarations
    # @rbs sources: Array[Outline::Namespace]
    #: (Project, Facts, Results::Decisions, Array[Unsaved::Note], Array[Guards::Note], Declarations, Array[Outline::Namespace]) -> void
    def held_code(project, facts, decisions, unsaved, guarded, declared, sources)
      variables = decisions.variables.filter_map { |variable| (type = variable.type) && [variable.owner, variable.name, type] } #: Array[[String, String, String]]
      return if variables.empty?

      taken = (unsaved.map { [_1.path, _1.line] } + guarded.map { [_1.path, _1.line] }).group_by(&:first).transform_values { |rows| rows.to_set(&:last) } #: Hash[String, Set[Integer]]
      files = ruby_texts(project)
      seen, written, writes = guard_starts(project, facts, declared, sources, files)
      notes = Guarded.notes(files, facts.controllers, variables, taken:, seen:, written:, writes:)
      project.held_at(notes.group_by(&:path).transform_values { |rows| rows.to_h { [_1.line, [_1.name, _1.type]] } })
    end

    # What lets a def start guarded beside what the text says: the public
    # methods that only calls on self the checker resolved can reach, and
    # the writes of an instance variable whose value the checker typed
    # without nil. Both come from one more read of the checked files; the
    # project reads them again before the check.
    # @rbs project: Project
    # @rbs facts: Facts
    # @rbs declared: Declarations
    # @rbs sources: Array[Outline::Namespace]
    # @rbs files: Hash[String, String]
    #: (Project, Facts, Declarations, Array[Outline::Namespace], Hash[String, String]) -> [Set[[String, Symbol]], Set[[String, Integer, String]], Array[Results::Assignment]]
    def guard_starts(project, facts, declared, sources, files)
      paths = files.keys
      answering = project.answering_results
      assignments = answering.assignments(paths)
      calls = project.calls(paths)
      # The calls of a file the checker gave no answer for are not among
      # the calls, so the file counts as one the check does not read.
      failed = answering.failed.merge(project.failed).select { |path, _| files.key?(path) }
      @unanswered.merge!(answering.failed.select { |path, _| files.key?(path) }) unless answering.equal?(project)
      project.reread
      written = assignments.group_by { [_1.path, _1.line, _1.name] }
                           .select { |_, rows| rows.all? { Results.arms(_1.type).none? { |arm| HOLLOW.include?(arm) || arm.end_with?("?") } } }
                           .keys.to_set #: Set[[String, Integer, String]]
      names = files.flat_map { |path, text| Parameters.names_in(path, text) }
      publics = Signatures::Writer.new(facts, declared, sources, @workspace.contracts).own_publics
      [Parameters.seen(publics, calls, names, unread_names(files.keys.to_set - failed.keys)), written, assignments]
    end

    # What sigfactory could not take from a file Steep raised on.
    # @rbs path: String
    # @rbs raised: String
    #: (String, String) -> String
    def unanswered(path, raised)
      "#{raised} on #{path}, so sigfactory took no type, write, or call from it"
    end

    # The types of a written value that may hold no value, or say nothing
    # of it.
    HOLLOW = %w[nil untyped top void bot].freeze #: Array[String]

    # The files of the app that may call one of its methods and that the
    # check does not read: templates, tests, scripts, and tasks. Each name
    # such a file holds, with the first file that holds it.
    UNREAD = %w[.rb .erb .rake .haml .slim .jbuilder .builder .ru .rabl].freeze #: Array[String]

    # The folders that hold no code of the app.
    NOT_CODE = %w[.git .sigfactory node_modules tmp log vendor public coverage sig].freeze #: Array[String]

    # @rbs checked: Set[String]
    #: (Set[String]) -> Hash[String, String]
    def unread_names(checked)
      root = @workspace.root
      found = {} #: Hash[String, String]
      Dir.glob("**/*", File::FNM_DOTMATCH, base: root).sort.each do |path|
        next if checked.include?(path) || NOT_CODE.include?(path.split("/").first)

        full = File.join(root, path)
        next unless File.file?(full)

        base = File.basename(path)
        next unless UNREAD.include?(File.extname(path)) || base == "Rakefile" || (File.extname(path).empty? && %w[bin script exe].include?(path.split("/").first))

        File.read(full, encoding: "UTF-8").scrub.scan(/[a-z_][a-zA-Z0-9_]*[?!]?/) { |word| found[word.to_s] ||= path }
      end
      found
    end

    # The defs of the app's controllers that every way in reaches only
    # after a library's guard that stands in the app, as Devise's
    # `authenticate_user!` with `current_user`. The project gets a note
    # there: self is the controller and the guard's interface, so the
    # reader has no nil in that def. Also why a callback of the app's own
    # that a controller runs does not guard.
    # @rbs project: Project
    # @rbs facts: Facts
    # @rbs declared: Declarations
    # @rbs sources: Array[Outline::Namespace]
    # @rbs unsaved: Array[Unsaved::Note]
    #: (Project, Facts, Declarations, Array[Outline::Namespace], Array[Unsaved::Note], ?reads: Array[Guards::Refusal]) -> [Array[Guards::Note], Array[Guards::Refusal]]
    def guarded_code(project, facts, declared, sources, unsaved, reads: [])
      guards = Signatures.guards(facts, declared, sources, @workspace.contracts, written: written(project, facts))
      @guards = guards
      return [[], []] if guards.empty?

      taken = unsaved.group_by(&:path).transform_values { |rows| rows.to_set(&:line) } #: Hash[String, Set[Integer]]
      notes, refusals = Guards.notes(ruby_texts(project), facts.controllers, guards, taken:, reads:)
      project.guarded_at(notes.group_by(&:path).transform_values { |rows| rows.to_h { [_1.line, _1.type] } })
      [notes, refusals]
    end

    # The defs and blocks of the checked code that run before a model's row
    # is written, each where its opening line can take a note. The project
    # gets those lines, so the checker reads self there as a record that
    # may not be saved. Code that can take no note stays a saved record's,
    # as all of it was before, and is not among the answer.
    # @rbs project: Project
    # @rbs facts: Facts
    #: (Project, Facts) -> Array[Unsaved::Note]
    def unsaved_code(project, facts)
      files = ruby_texts(project)
      notes, = Unsaved.notes(files, Unsaved.reached(files, facts.models))
      project.unsaved_at(noted(notes))
      notes
    end

    # The diagnostics that a check gives only when every method of a model
    # that can take a note is read as code before the write, and not just
    # the ones that Rails runs there: what the check let pass by taking
    # those methods to run on a saved record. checked is what the check
    # gave for the same paths. A diagnostic counts when it sits in such a
    # method at a place where the check had none of its kind, so one that
    # only names the type of self in other words does not.
    #
    # The project reads the code as the check did again once this is done.
    # @rbs project: Project
    # @rbs facts: Facts
    # @rbs unsaved: Array[Unsaved::Note]
    # @rbs paths: Array[String]
    # @rbs checked: Array[Diagnostic]
    #: (Project, Facts, Array[Unsaved::Note], Array[String], Array[Diagnostic]) -> Array[Diagnostic]
    def taken_as_saved(project, facts, unsaved, paths, checked)
      files = ruby_texts(project)
      notes, = Unsaved.notes(files, Unsaved.taken(files, facts.models, unsaved.map(&:reached)))
      return [] if notes.empty?

      methods = notes.map(&:reached)
      seen = checked.to_set { [_1.path, _1.line, _1.column, _1.id] }
      project.unsaved_at(noted(unsaved + notes))
      found = project.diagnostics(paths).filter_map do |diagnostic, call|
        next if seen.include?([diagnostic.path, diagnostic.line, diagnostic.column, diagnostic.id])

        method = Unsaved.around(diagnostic.path, diagnostic.line, methods) or next
        read = call ? Diagnosis.rewrite(diagnostic, call, facts, method) : diagnostic
        read.with(message: Diagnosis.saved(read.message))
      end
      project.unsaved_at(noted(unsaved))
      found
    end

    # The app's checked Ruby files by path, each with its text.
    # @rbs project: Project
    #: (Project) -> Hash[String, String]
    def ruby_texts(project) = project.checked_files.select { _1.end_with?(".rb") }.to_h { [_1, text_of(_1) || ""] }

    # What the project takes of the notes: by path, each line with the type
    # of its model's record when that may not be saved.
    # @rbs notes: Array[Unsaved::Note]
    #: (Array[Unsaved::Note]) -> Hash[String, Hash[Integer, String]]
    def noted(notes)
      notes.group_by(&:path).transform_values { |rows| rows.to_h { [_1.line, Signatures.unsaved(_1.owner.delete_prefix("::"))] } }
    end

    # What the app's own signature files claim that the booted app denies,
    # as diagnostics with no kind, so the shelf can hold them. A name the
    # signatures write resolves as Steep resolves it, through sigfactory's
    # signatures too: those declare the facts' classes and modules and the
    # outlines'.
    # @rbs declared: Declarations
    # @rbs facts: Facts
    # @rbs sources: Array[Outline::Namespace]
    #: (Declarations, Facts, Array[Outline::Namespace]) -> Array[Diagnostic]
    def denied_claims(declared, facts, sources)
      known = Set.new([*facts.namespaces.map(&:name), *facts.models.map(&:name), *sources.map(&:name)])
      claims = declared.claims(->(name) { known.include?(name) })
      FalseSignatures.of(claims, facts.answers, sources.map(&:name)).map do |finding|
        at = finding.at
        Diagnostic.new(path: at.path, line: at.line, column: at.column, severity: "error", id: FalseSignatures::ID,
                       message: finding.message, model: nil, kind: nil, name: nil, suggestion: nil, nil_read: nil)
      end
    end

    # Every diagnostic of the files, each rewritten in the model's words
    # when the facts explain it, and what the app denies of the signature
    # files among them. With untyped, each call Steep could not check for
    # an untyped receiver too: the shelf holds their number per file and
    # method, so new code cannot add one unseen. Without a shelf they are
    # left out, because an app starts with hundreds. unsaved is the code
    # that the project reads as running before a row is written.
    # @rbs project: Project
    # @rbs facts: Facts
    # @rbs denied: Array[Diagnostic]
    # @rbs unsaved: Array[Unsaved::Note]
    # @rbs paths: Array[String]
    # @rbs untyped: bool
    #: (Project, Facts, Array[Diagnostic], Array[Unsaved::Note], Array[String], untyped: bool) -> Array[Diagnostic]
    def diagnose(project, facts, denied, unsaved, paths, untyped:)
      checked = project.diagnostics(paths, untyped: untyped)
      explained(checked, facts, denied + changed_reads(project, facts, paths), unsaved, paths)
    end

    # The reads the checker took as not nil after a test of a reader that
    # Signatures marks pure, where a change of the record can come between
    # the test and the read, as diagnostics the shelf can hold. It reuses
    # the typing of the check just run.
    # @rbs project: Project
    # @rbs facts: Facts
    # @rbs paths: Array[String]
    #: (Project, Facts, Array[String]) -> Array[Diagnostic]
    def changed_reads(project, facts, paths)
      pure, read_only = Signatures.reader_declarations(facts)
      # A guard's reader is written pure, and its test changes nothing.
      (@guards || []).each do |guard|
        pure << "::#{guard.owner}##{guard.reader}"
        read_only << "::#{guard.owner}##{guard.test}"
      end
      (@pure_results || []).each do |name|
        pure << name
        read_only << name
      end
      files = ruby_texts(project)
      files = files.slice(*paths) unless paths.empty?
      # A column writer changes only its column and the belongs_to keyed by
      # it where the app holds the bodies the shipped contract checked.
      writes = {} #: Hash[String, Set[String]]
      writes = Signatures.column_writes(facts) unless Contracts.unwritten(@workspace.contracts, facts.bodies, Signatures::COLUMN_WRITE)
      ChangedReads.of(files, project.calls(paths), pure, read_only, writes).map(&:diagnostic)
    end

    # What the project gave for the paths, each diagnostic in the model's
    # words where the facts explain it, with the denied claims among them.
    # @rbs checked: Array[[Diagnostic, (Call | Read)?]]
    # @rbs facts: Facts
    # @rbs denied: Array[Diagnostic]
    # @rbs unsaved: Array[Unsaved::Note]
    # @rbs paths: Array[String]
    #: (Array[[Diagnostic, (Call | Read)?]], Facts, Array[Diagnostic], Array[Unsaved::Note], Array[String]) -> Array[Diagnostic]
    def explained(checked, facts, denied, unsaved, paths)
      reached = unsaved.map(&:reached)
      found = checked.map do |diagnostic, call|
        call ? Diagnosis.rewrite(diagnostic, call, facts, Unsaved.around(diagnostic.path, diagnostic.line, reached)) : diagnostic
      end
      among(found, denied.select { paths.empty? || paths.include?(_1.path) })
    end

    # The denied claims put among Steep's diagnostics, which come file by
    # file in the order Project reads the files: each goes in its file
    # before the first diagnostic that starts after it, so Steep's own
    # order stands.
    # @rbs found: Array[Diagnostic]
    # @rbs denied: Array[Diagnostic]
    #: (Array[Diagnostic], Array[Diagnostic]) -> Array[Diagnostic]
    def among(found, denied)
      return found if denied.empty?

      steep = found.group_by(&:path)
      mine = denied.group_by(&:path)
      # Project orders the files as Pathname does, which reads a slash as
      # the lowest character.
      (steep.keys | mine.keys).sort_by { _1.tr("/", "\0") }.flat_map do |path|
        pending = (mine[path] || []).sort_by { [_1.line, _1.column] }
        merged = (steep[path] || []).flat_map do |diagnostic|
          earlier = pending.take_while { _1.line < diagnostic.line || (_1.line == diagnostic.line && _1.column < diagnostic.column) }
          pending = pending.drop(earlier.size)
          [*earlier, diagnostic]
        end
        merged + pending
      end
    end

    # @rbs result: Baseline::Result
    # @rbs shelf: bool
    #: (Baseline::Result, shelf: bool) -> String
    def summary(result, shelf:)
      printed = count(result.printed.size, "diagnostic")
      shelf ? "#{printed} (#{result.hidden} in the baseline)" : printed
    end

    # @rbs number: Integer
    # @rbs noun: String
    #: (Integer, String) -> String
    def count(number, noun) = "#{number} #{noun}#{number == 1 ? "" : "s"}"

    # The facts as committed, for CI: a missing or stale file is a failure,
    # never a reason to boot the app. Facts that do not answer a name the
    # app's own signature files claim are stale, and the claim says where
    # it is written.
    # @rbs claims: FalseSignatures::Claims
    #: (FalseSignatures::Claims) -> Facts?
    def frozen_facts(claims)
      path = File.join(@workspace.root, Workspace::FACTS)
      unless File.file?(path)
        @err.puts "sigfactory: #{Workspace::FACTS} is missing; run sigfactory rbs"
        return nil
      end
      begin
        facts = Facts.load(path)
      rescue Facts::Invalid => e
        @err.puts "sigfactory: #{Workspace::FACTS} cannot be read (#{e.message}); run sigfactory rbs"
        return nil
      end
      if (name, at = claims.unanswered(facts.answers))
        @err.puts "sigfactory: #{at.path}:#{at.line} names #{name}, which #{Workspace::FACTS} does not answer; run sigfactory rbs"
        return nil
      end
      if @workspace.other_ruby?(facts)
        @err.puts "sigfactory: #{Workspace::FACTS} was written on Ruby #{facts.ruby}, and this is Ruby #{Inputs::RUBY}; run sigfactory rbs"
        return nil
      end
      if (changed = @workspace.changed_input(facts))
        @err.puts "sigfactory: #{changed} changed since #{Workspace::FACTS} was written; run sigfactory rbs"
        return nil
      end
      facts
    end

    # Only this report needs the origins of non-query calls.
    # @rbs json: bool
    #: (json: bool) -> Integer
    def roots(json:)
      prepared = prepare(frozen: false) or return 2
      project = prepared.first
      ranked = Unchecked.roots(project.queries(roots: true))
      ranked.each do |row|
        @out.puts(json ? JSON.generate(row.to_h) : "#{row.count}  #{row.root}  #{row.reason}. #{row.fix}")
      end
      @err.puts "#{count(ranked.sum(&:count), "call")} by first untyped receiver in the chain"
      0
    end

    # What the facts leave untyped and what the signatures leave out, by
    # the class or module each belongs to. A library's class or module that
    # no signature the app reads declares is counted by its library, after
    # the rest, unless all asks for each: an app with no RBS collection has
    # hundreds, and they would hide what the app can do something about.
    # @rbs json: bool
    # @rbs all: bool
    #: (json: bool, ?all: bool) -> Integer
    def untyped(json:, all: false)
      project = Project.open(@workspace.root)
      declared, facts = declared_facts(project)
      reasons = {} #: Hash[String, String]
      sources = @workspace.outlines(facts, project.checked_files, group_reasons: reasons)
      groups = reasons.map { |where, why| [where, Facts::Untyped.new(subject: "spec group", reason: why, fix: nil, library: nil)] } #: Array[[String, Facts::Untyped]]
      decisions = Results::NONE
      _, decisions, = write_signatures(project, facts, declared, sources) if facts.types_from_bodies
      owned = facts.models.flat_map { |model| model.untyped.map { [model.name, _1] } } #: Array[[String, Facts::Untyped]]
      unread = facts.templates.filter_map do |template|
        reason = template.unread or next
        [template.path, Facts::Untyped.new(subject: "template", reason: "#{reason}, so the checker does not read it", fix: nil, library: nil)]
      end #: Array[[String, Facts::Untyped]]
      tests = if (reason = project.tests_unread)
                [*([[Init::STEEPFILE, Facts::Untyped.new(subject: "test/ and spec/", reason: "#{reason}, so the checker does not read the tests although check_tests is on",
                                                        fix: "add `check \"test\"` to the target that checks app/", library: nil)]] if facts.check_tests),
                 *([[Init::STEEPFILE, Facts::Untyped.new(subject: "db/", reason: "#{reason}, so the checker does not read db/ although check_db is on",
                                                        fix: "add `check \"db\"` to the target that checks app/", library: nil)]] if facts.check_db),
                 *([[Init::STEEPFILE, Facts::Untyped.new(subject: "config/, Rake tasks, and scripts", reason: "#{reason}, so the checker does not read them although check_scripts is on",
                                                        fix: "add `check \"config\"` and the other files to the target that checks app/", library: nil)]] if facts.check_scripts),
                 *([[Init::STEEPFILE, Facts::Untyped.new(subject: "config/", reason: "#{reason}, so the checker does not read the configuration files although check_config is on",
                                                        fix: "add the configuration files to the target that checks app/", library: nil)]] if facts.check_config && !facts.check_scripts),
                 *([[Init::STEEPFILE, Facts::Untyped.new(subject: "lib/tasks/", reason: "#{reason}, so the checker does not read the tasks although check_tasks is on",
                                                        fix: "add the task files to the target that checks app/", library: nil)]] if facts.check_tasks && !facts.check_scripts)]
              else
                []
              end #: Array[[String, Facts::Untyped]]
      rake = facts.rake_files
      raking = if rake && rake.extends.empty?
                 why = rake.skipped || (rake.error && "requiring #{RakeFiles::FEATURE} raised #{rake.error}") || "Rake extends main with nothing"
                 [[Init::STEEPFILE, Facts::Untyped.new(subject: "Rake files", reason: "#{why}, so the checker reads their top level as Object", fix: nil, library: nil)]]
               else
                 project.rake_files_unwrapped.map do |path, why|
                   [path, Facts::Untyped.new(subject: "Rake file", reason: "#{why}, so the checker reads its top level as Object, not as Rake's main", fix: nil, library: nil)]
                 end
               end #: Array[[String, Facts::Untyped]]
      reads = [] #: Array[Guards::Refusal]
      _, refusals = guarded_code(project, facts, declared, sources, [], reads:)
      guarding = refusals.map do |refusal|
        [refusal.callback.split("#").first.delete_prefix("::"),
         Facts::Untyped.new(subject: "callback #{refusal.callback.split("#").last} (#{refusal.path}:#{refusal.line})",
                            reason: "#{refusal.reason}, so the defs it runs before keep nil", fix: nil, library: nil)]
      end #: Array[[String, Facts::Untyped]]
      reads.each do |read|
        owner, _, name = read.callback.partition("#")
        guarding << [owner.delete_prefix("::"), Facts::Untyped.new(subject: "method #{name} (#{read.path}:#{read.line})", reason: read.reason, fix: nil, library: nil)]
      end
      entries = owned + unread + tests + raking + groups + guarding + unsettled(project, facts) + Signatures.untyped(facts, declared, sources, @workspace.contracts, decisions, written: written(project, facts), calls: @workspace.module_calls(project.checked_files))
      sorted = entries.each_with_index.sort_by { |(owner, _), index| [owner, index] }.map(&:first)
      if json
        sorted.each { |owner, entry| @out.puts JSON.generate({ owner: owner, subject: entry.subject, reason: entry.reason, fix: entry.fix, library: entry.library }) }
        return 0
      end

      counted, listed = all ? [[], sorted] : sorted.partition { |_, entry| entry.library }
      listed.each do |owner, entry|
        @out.puts "#{owner} #{entry.subject}: #{entry.reason}"
        @out.puts "  fix: #{entry.fix}" if entry.fix
      end
      counted.group_by { |_, entry| entry.library.to_s }.sort.each do |library, found|
        @out.puts "#{library}: #{found.size} #{found.size == 1 ? "class or module" : "classes and modules"} that no signature the app reads declares, written untyped as the booted app reports them"
      end
      @out.puts "  sigfactory has no type of its own for them yet; sigfactory untyped --all lists each" unless counted.empty?
      0
    end
  end
end

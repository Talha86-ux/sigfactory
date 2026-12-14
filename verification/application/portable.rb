# frozen_string_literal: true

# Compare the same source files with core alone and with static readers.
# No target Steepfile, Gemfile, initializers or application RBS are loaded.
require "json"
require "fileutils"
require "tmpdir"
require "rbs"
require_relative "../models/portable_schema"
require_relative "../testing/portable_tests"
require_relative "portable_probes"
require_relative "portable_flow"
require_relative "../queries/portable_updates"
require_relative "portable_predicates"
require_relative "../web/portable_actions"
require_relative "portable_effects"
require_relative "../values/portable_scalars"
require_relative "../values/portable_constants"
require_relative "../values/portable_objects"
require_relative "../values/portable_tally"
require_relative "../values/portable_numeric"
require_relative "../values/portable_format"
require_relative "../web/portable_parameters"
require_relative "../contracts/contracts"
require_relative "../web/portable_routes"
require_relative "../testing/portable_integration"
require_relative "../testing/portable_capybara"
require_relative "../web/portable_devise"
require_relative "../testing/portable_controller_tests"
require_relative "portable_skeletons"
require_relative "../web/portable_cookies"
require_relative "../web/portable_redirects"
require_relative "portable_library_surface"
require_relative "../web/portable_controller_responses"
require_relative "../queries/portable_model_queries"
require_relative "../models/portable_typed_ids"
require_relative "../models/portable_association_extensions"
require_relative "../models/portable_association_blocks"
require_relative "../queries/portable_named_scopes"
require_relative "../models/portable_concerns"
require_relative "../models/portable_singular_associations"
require_relative "../models/portable_through_associations"
require_relative "../models/portable_polymorphic_associations"
require_relative "../queries/portable_missing_delegation"
require_relative "../dependencies/dependency_composition"
require_relative "../web/portable_application"
require_relative "../dependencies/portable_gem_constants"
require_relative "../testing/portable_assertion_calls"
require_relative "../testing/portable_cable_assertions"
require_relative "../models/portable_global_id"
require_relative "../models/portable_reader_expressions"
require_relative "portable_standard_libraries"
require_relative "../signatures/candidates"
require_relative "../../lib/sigfactory/scarp_project"

module Portable
  # The standard libraries the checked files require by name, such as
  # tmpdir for Dir.mktmpdir, whose signatures the rbs gem ships.
  def self.required_libraries(files)
    shipped = shipped_libraries
    required = files.values.flat_map { _1.scan(/^\s*require\s+["']([a-z0-9_]+)["']\s*$/).flatten }.uniq
    # Active Support loads date, so a Rails app that names Date or DateTime
    # has them; json reopens DateTime, which alone would declare it bare.
    required << "date" if files.values.any? { _1.match?(/\bDate(?:Time)?\b/) }
    required.uniq.sort & shipped
  end

  def self.shipped_libraries
    Dir[File.join(Gem.loaded_specs.fetch("rbs").full_gem_path, "stdlib", "*")].map { File.basename(_1) }.sort
  end

  LOADED_LIBRARY_ASSUMPTIONS = [
    "the app boots every framework its lock holds",
    "a library's signature is the rbs gem's, written for the Ruby it came with; a newer copy of the library in the lock is not compared with it",
    "a class of a library is the one the frameworks loaded: what the app's other gems add to it at boot is not listed and stays refused"
  ].freeze

  # The standard libraries a process with the app's gems has once the
  # frameworks are loaded, by the require names the surface conformance saw.
  # The app's files name their constants, such as URI, with no require of
  # their own, so the signatures the rbs gem ships for them are read too.
  # A folder of the rbs gem is named after the require, with a dash where
  # the require has a slash (net-http).
  def self.loaded_libraries(output)
    path = File.join(output, "library_surface_observations.json")
    return [[], { unresolved: "no Rails surface conformance" }] unless File.file?(path)
    observation = JSON.parse(File.read(path))
    return [[], { unresolved: observation["unresolved"] }] if observation["unresolved"]
    features = observation["features"] or return [[], { unresolved: "the surface conformance lists no loaded files" }]
    libraries = shipped_libraries.select { features.include?(_1) || features.include?(_1.tr("-", "/")) }
    [libraries, { libraries: libraries, assumptions: LOADED_LIBRARY_ASSUMPTIONS }]
  end

  # Where the rbs gem's signature of a library leaves out a form Ruby takes,
  # the form is added as one more overload.
  LIBRARY_FORMS = {
    # Open3.capture2e takes an environment hash first and spawn options
    # last, such as chdir:, as Process.spawn does.
    "open3" => "module ::Open3\n  def self?.capture2e: (::Hash[::String, ::String?], *::String, **untyped) -> [::String, ::Process::Status]\n" \
               "                     | (*::String, **untyped) -> [::String, ::Process::Status]\n                     | ...\nend\n"
  }.freeze

  # Each app module that exactly one class includes, by that class, when
  # the signatures declare it.
  def self.sole_includers(files, classes, elsewhere = Set.new)
    outlines = files.flat_map { |path, text| path.end_with?(".rb") ? Sigfactory::Outline.of(text) : [] }
    names = outlines.map(&:name).to_set
    includers = {}
    outlines.each do |outline|
      outline.includes.each { (includers[PortableSkeletons.resolve(_1, names)] ||= Set.new) << outline.name }
    end
    includers.reject! { |mod, _| mixed_elsewhere?(elsewhere, mod) }
    sole = includers.filter_map { |mod, owners| [mod, owners.first] if names.include?(mod) && owners.one? && classes.include?(owners.first) }.to_h
    # A module that one such module alone includes runs on the same class.
    loop do
      more = includers.filter_map do |mod, owners|
        [mod, sole[owners.first]] if !sole.key?(mod) && names.include?(mod) && owners.one? && sole.key?(owners.first)
      end.to_h
      break if more.empty?
      sole.merge!(more)
    end
    sole
  end

  # The names of the modules some code mixes in where Outline does not see
  # it: a call with a receiver, such as ActiveStorage::DiskController.include
  # M, or one inside a block or a method, such as class_eval do include M.
  # Such a module also runs on what that code names, so no self is given.
  def self.mixed_elsewhere(files)
    found = Set.new
    files.each do |path, text|
      next unless path.end_with?(".rb")
      walk = lambda do |node, in_body|
        if node.is_a?(Prism::CallNode) && %i[include extend prepend].include?(node.name) &&
           (!in_body || (node.receiver && !node.receiver.is_a?(Prism::SelfNode)))
          (node.arguments&.arguments || []).each do |arg|
            found << arg.slice.delete_prefix("::") if arg.is_a?(Prism::ConstantReadNode) || arg.is_a?(Prism::ConstantPathNode)
          end
        end
        case node
        when Prism::ClassNode, Prism::ModuleNode
          (node.body&.body || []).each { walk.(_1, true) }
        when Prism::ProgramNode
          node.statements.body.each { walk.(_1, true) }
        else
          node.compact_child_nodes.each { walk.(_1, false) }
        end
      end
      walk.(Prism.parse(text).value, true)
    end
    found
  end

  # Whether a module's name may be one of those names.
  def self.mixed_elsewhere?(elsewhere, name)
    elsewhere.any? { name == _1 || name.end_with?("::#{_1}") }
  end

  # Each app module two or more declared classes include directly, and no
  # module does, with those classes.
  def self.shared_includers(files, classes)
    outlines = files.flat_map { |path, text| path.end_with?(".rb") ? Sigfactory::Outline.of(text) : [] }
    names = outlines.map(&:name).to_set
    includers = {}
    outlines.each do |outline|
      outline.includes.each { (includers[PortableSkeletons.resolve(_1, names)] ||= Set.new) << outline.name }
    end
    includers.filter_map do |mod, owners|
      [mod, owners.to_a.sort] if names.include?(mod) && owners.size > 1 && owners.all? { classes.include?(_1) }
    end.to_h
  end

  # The app modules each module's source includes, by name.
  def self.module_includes(files, name)
    outlines = files.flat_map { |path, text| path.end_with?(".rb") ? Sigfactory::Outline.of(text) : [] }
    names = outlines.map(&:name).to_set
    modules = outlines.select { _1.kind == "module" }.to_set(&:name)
    outlines.select { _1.name == name }.flat_map(&:includes).map { PortableSkeletons.resolve(_1, names) }.uniq.select { modules.include?(_1) }
  end

  # A module and its ClassMethods with the methods its source defines,
  # untyped: the defs in its body, and those in its `class_methods do`.
  def self.concern_signature(files, name, extendable, included)
    instance = []
    singleton = []
    constants = []
    files.each do |path, text|
      next unless path.end_with?(".rb")
      outlines = Sigfactory::Outline.of(text).select { _1.name == name }
      next if outlines.empty?
      instance.concat(outlines.flat_map(&:defined_methods).reject(&:singleton))
      constants.concat(outlines.flat_map(&:constants))
      Prism.parse(text).value.breadth_first_search do |node|
        next false unless node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :class_methods && node.block.is_a?(Prism::BlockNode)
        body = node.block.body&.slice.to_s
        singleton.concat(Sigfactory::Outline.of("module M\n#{body}\nend\n").flat_map(&:defined_methods).reject(&:singleton))
        false
      end
    end
    render = lambda do |methods|
      methods.uniq(&:name).map do |method|
        visibility = method.visibility == "private" ? "private " : ""
        "  #{visibility}def #{Sigfactory::Signatures.method_name(method.name)}: " \
          "#{Sigfactory::Signatures.parameters(method.parameters)} #{Sigfactory::Signatures::BLOCK} -> untyped\n"
      end.join
    end
    concern = extendable && files.any? { |path, text| path.end_with?(".rb") && text.include?("extend ActiveSupport::Concern") &&
      Sigfactory::Outline.of(text).any? { _1.name == name } }
    # A constant is declared untyped: the concern's own text settles no type
    # the checker would trust, and a class it names is declared elsewhere.
    classes = files.flat_map { |path, text| path.end_with?(".rb") ? Sigfactory::Outline.of(text).map(&:name) : [] }
    consts = constants.uniq.reject { classes.include?("#{name}::#{_1}") }.map { "  #{_1}: untyped\n" }.join
    mixins = module_includes(files, name).select { included.include?(_1) }.map { "  include ::#{_1}\n" }.join
    "module ::#{name}\n#{"  extend ::ActiveSupport::Concern\n" if concern}#{mixins}#{consts}#{render.(instance)}end\n" \
      "module ::#{name}::ClassMethods\n#{render.(singleton)}end\n"
  end

  # The files with the `included do` block of each such concern noted as
  # the class that includes it, which is where Active Support runs it. A
  # file that defines one of them and holds one such block takes the note
  # at the end of the line the block opens on.
  def self.included_blocks(files, owners)
    files.to_h do |path, text|
      next [path, text] unless path.end_with?(".rb")
      names = Sigfactory::Outline.of(text).map(&:name) & owners.keys
      opening = /^([ \t]*included do[ \t]*)$/
      next [path, text] unless names.one? && text.scan(opening).one?
      [path, text.sub(opening) { "#{Regexp.last_match(1)} # @type self: #{owners.fetch(names.first)}" }]
    end
  end

  # The table each model of a booted copy uses, where the copy's model
  # file is the checked one, byte for byte.
  def self.booted_tables(output, files)
    booted_models(output, files).transform_values { _1["table"] }.compact
  end

  # Each model of a booted copy, where its model file is the checked one.
  def self.booted_models(output, files)
    path = "#{output}/writer_observations.json"
    return {} unless File.file?(path)
    conformance = JSON.parse(File.binread(path))
    return {} if conformance["unresolved"]
    conformance.fetch("models").filter_map do |name, row|
      source = files[row.fetch("path")]
      [name, row] if source && Digest::SHA256.hexdigest(source) == row.fetch("digest")
    end.to_h
  end

  # Yields the project the checker reads for these files and signatures, and
  # its folder: every stage is measured on it, and the last one is kept.
  def self.checking(files, signatures, loaded = [])
    Dir.mktmpdir do |dir|
      libraries = (required_libraries(files) | loaded).sort.map { "  library #{_1.dump}\n" }.join
      File.write("#{dir}/Steepfile", <<~STEEP)
        target :application do
          disable_collection
        #{libraries}  signature "sig"
          check "app", "test", "lib"
        end
      STEEP
      forms = (required_libraries(files) | loaded).filter_map { LIBRARY_FORMS[_1] }.join
      # A block Ruby runs on an instance, such as `before_action do`, reads
      # as that instance when the signatures declare its class.
      declared = (signatures + forms).scan(/^\s*(class|module) ::([A-Z]\w*(?:::[A-Z]\w*)*)/)
      names = declared.to_set(&:last)
      classes = declared.filter_map { |kind, name| name if kind == "class" }.to_set
      # A module that one declared class alone includes runs its defs, its
      # ClassMethods, and its `included do` callbacks on that class. Such a
      # module no contract declares is declared empty, with an empty
      # ClassMethods, so the checker reads its bodies with that self; it
      # claims no method.
      elsewhere = mixed_elsewhere(files)
      sole = sole_includers(files, classes, elsewhere)
      # One that several declared classes include runs on any of them: its
      # self is their union, so a call checks only where every one answers.
      # It goes in annotations, which take a union only without parentheses.
      common = shared_includers(files, classes).reject { |mod, owners| sole.key?(mod) || mixed_elsewhere?(elsewhere, mod) || owners.any? { (signatures + forms).include?("class ::#{_1}[") } }
      union = ->(owners, single) { owners.map { single ? "singleton(::#{_1})" : "::#{_1}" }.join(" | ") }
      # The app modules these include are declared the same way, with no
      # self where more than one class or module includes them.
      concerns = []
      queue = (sole.keys + common.keys).sort_by { _1.count(":") }
      until queue.empty?
        name = queue.shift
        next if names.include?(name) || (name.include?("::") && !names.include?(name.rpartition("::").first))
        concerns << name
        names << name << "#{name}::ClassMethods"
        queue.concat(module_includes(files, name))
      end
      concern_text = concerns.map { concern_signature(files, _1, names.include?("ActiveSupport"), names) }.join
      unless concern_text.empty? || names.include?("ActiveSupport::Concern") || !names.include?("ActiveSupport")
        concern_text = "module ::ActiveSupport::Concern\n  def class_methods: () { () -> void } -> untyped\n" \
                       "  def included: (?untyped) ?{ () -> void } -> untyped\nend\n" + concern_text
      end
      # The class that includes each one answers its methods.
      sole.slice(*concerns).each do |mod, owner|
        next if (signatures + forms).include?("class ::#{owner}[")
        concern_text << "class ::#{owner}\n  include ::#{mod}\n  extend ::#{mod}::ClassMethods\nend\n"
      end
      common.slice(*concerns).each do |mod, owners|
        owners.each { concern_text << "class ::#{_1}\n  include ::#{mod}\n  extend ::#{mod}::ClassMethods\nend\n" }
      end
      # self.class in such a module's defs is the including class: Steep
      # reads it from the module, the last part of the self type.
      sole.each do |mod, owner|
        next unless declared.include?(["module", mod]) || concerns.include?(mod)
        next if (signatures + forms).include?("class ::#{owner}[")
        klass = concerns.include?(mod) ? "singleton(::#{owner}) & ::#{mod}::ClassMethods" : "singleton(::#{owner})"
        concern_text << "module ::#{mod}\n  def class: () -> (#{klass})\nend\n"
      end
      # Rails runs a controller macro's lambdas, such as rate_limit's with:,
      # on the controller that takes the request; each declared controller
      # takes them with that self, as Signatures#controller_macros writes.
      parents = (signatures + forms).scan(/^\s*class ::([A-Z]\w*(?:::[A-Z]\w*)*) < ::([A-Z]\w*(?:::[A-Z]\w*)*)/).to_h
      controller = lambda do |name|
        seen = Set.new
        name = parents[name] while name && seen.add?(name) && !Sigfactory::Signatures::CONTROLLERS.include?(name)
        Sigfactory::Signatures::CONTROLLERS.include?(name)
      end
      classes.select { controller.(_1) && !Sigfactory::Signatures::CONTROLLERS.include?(_1) }.sort.each do |name|
        callback = "^() [self: ::#{name}] -> untyped"
        macros = Sigfactory::Signatures::CONTROLLER_MACROS.map do |_, macro, options, before, after, block|
          kinds = options.empty? ? [[nil, nil]] : [callback, "Symbol"].product([callback, "Symbol"])
          shapes = kinds.map do |first, second|
            lambdas = [first && "?#{options[0]}: #{first}", second && "?#{options[1]}: #{second}"].compact
            parameters = [before, *lambdas, after].reject(&:empty?).join(", ").gsub("SELF", "::#{name}")
            "(#{parameters})#{block.sub("SELF", "::#{name}")} -> untyped"
          end
          "  def self.#{macro}: #{shapes.join("\n    | ")}\n"
        end
        concern_text << "class ::#{name}\n#{macros.join}end\n"
      end
      # An app helper runs in the app's view, which Rails builds from
      # ActionView::Base with the routes and every app helper included
      # (ActionView::Rendering.build_view_context_class), so a helper's self
      # is that view.
      helpers = files.filter_map do |path, text|
        next unless path.start_with?("app/helpers/") && path.end_with?(".rb")
        Sigfactory::Outline.of(text).filter_map { _1.name if _1.kind == "module" && declared.include?(["module", _1.name]) }
      end.flatten.uniq.sort
      helpers = [] unless classes.include?("ActionView::Base")
      helpers = helpers.reject { mixed_elsewhere?(elsewhere, _1) }
      unless helpers.empty?
        # A controller's helper_method names a method the view answers by
        # calling the controller's, so the view takes it untyped.
        shared = files.flat_map do |path, text|
          next [] unless path.start_with?("app/controllers/") && path.end_with?(".rb")
          Prism.parse(text).value.breadth_first_search_all { _1.is_a?(Prism::CallNode) && _1.receiver.nil? && _1.name == :helper_method }
            .flat_map { (_1.arguments&.arguments || []).grep(Prism::SymbolNode).map(&:unescaped) }
        end.uniq.grep(/\A[a-z_]\w*[?!]?\z/).sort
        concern_text << "class ::ActionView::Base\n#{helpers.map { "  include ::#{_1}\n" }.join}" \
          "#{shared.map { "  def #{_1}: (*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped\n" }.join}end\n"
      end
      checked = included_blocks(files, sole.slice(*concerns).transform_values { "singleton(::#{_1})" }
        .merge(common.slice(*concerns).transform_values { union.(_1, true) }))
      checked.merge("sig/models.rbs" => "#{signatures}\n#{forms}#{concern_text}").each do |path, text|
        file = File.join(dir, path)
        FileUtils.mkdir_p(File.dirname(file))
        File.binwrite(file, text)
      end
      project = Sigfactory::Project.open(dir)
      self_of = lambda do |name|
        if helpers.include?(name) && !sole.key?(name)
          "::ActionView::Base & ::#{name}"
        elsif name.end_with?("::ClassMethods")
          owner = sole[name.delete_suffix("::ClassMethods")]
          shared_owners = common[name.delete_suffix("::ClassMethods")]
          if owner then "singleton(::#{owner}) & ::#{name}"
          elsif shared_owners then union.(shared_owners, true)
          end
        else
          sole[name]&.then { "::#{_1} & ::#{name}" } || common[name]&.then { union.(_1, false) }
        end
      end
      instance_of = ->(name) { classes.include?(name) ? "::#{name}" : self_of.(name) }
      project.implementing(->(name) { names.include?(name) }, self_of, instance_of)
      raise "Incomplete file set" unless project.checked_files.sort == files.keys.sort
      yield project, dir
    end
  end

  def self.measure(files, signatures, loaded = [])
    checking(files, signatures, loaded) do |project|
      ds = project.diagnostics(untyped: true).map { |d, _| d.to_h.slice(:path, :line, :column, :id, :severity, :message) }
      { distinct: ds.uniq.map { _1[:severity] }.tally, distinct_untyped: ds.uniq.count { _1[:id] == "Sigfactory::UntypedCall" },
      codes: ds.map { _1[:id] }.tally, severity: ds.map { _1[:severity] }.tally, diagnostics: ds }
    end
  end

  # Writes the folder the checker read at the last stage: the Steepfile, the
  # signatures, and each Ruby file as the checker read it, with the comments
  # that say whose a block's defs are. A checker run in that folder gives the
  # last stage again, so another tool can read more of it than the counts,
  # such as each call (metrics/call_gap.rb). The stage's own folder is
  # temporary, and the app's files alone lack those comments.
  def self.keep_checked(files, signatures, folder, loaded = [])
    checking(files, signatures, loaded) do |project, dir|
      FileUtils.mkdir_p("#{folder}/sig")
      FileUtils.cp("#{dir}/Steepfile", folder)
      FileUtils.cp("#{dir}/sig/models.rbs", "#{folder}/sig")
      project.checked_files.each do |path|
        FileUtils.mkdir_p(File.dirname("#{folder}/#{path}"))
        File.write("#{folder}/#{path}", project.source(path))
      end
    end
  end

  def self.run(root, output, cache, dependency_bundle: nil)
    files = Dir.glob("{app,test,lib}/**/*.rb", base: root).sort.to_h do |name|
      path = File.realpath(File.join(root, name))
      raise "Source outside root" unless path.start_with?(root + "/")
      [name, File.binread(path)]
    end
    schema = File.binread("#{root}/db/schema.rb")
    lock = File.binread("#{root}/Gemfile.lock")
    report = PortableSchema.scan(files.select { |name, _| name.start_with?("app/") }, schema, booted_tables(output, files))
    observation = PortableModelQueries.observation("#{output}/model_query_observations.json", File.binread("#{root}/Gemfile.lock"), cache)
    report[:association_extensions] = PortableAssociationExtensions.enrich(files, report.fetch(:models), schema, observation)
    report[:typed_ids] = PortableTypedIds.enrich(root, cache, files, report.fetch(:models), "#{output}/typed_id_observations.json")
    report[:money] = PortableMoney.enrich(root, cache, files, report.fetch(:models), "#{output}/money_observations.json")
    report[:temporal] = PortableTemporal.enrich(root, report.fetch(:models), observation, cache, "#{output}/temporal_postgres_observations.json")
    report[:association_blocks] = PortableAssociationBlocks.enrich(files, report.fetch(:models), schema, observation)
    report[:singular_associations] = PortableSingularAssociations.enrich(files, report.fetch(:models), schema, observation)
    report[:through_associations] = PortableThroughAssociations.enrich(files, report.fetch(:models), observation)
    report[:polymorphic_associations] = PortablePolymorphicAssociations.enrich(files, report.fetch(:models), observation)
    extensions = report.values_at(:association_extensions, :association_blocks).flatten
    report[:summary][:columns] = report.fetch(:models).sum { _1.fetch(:columns).count { |column| column[:type] } }
    report[:summary][:associations] = report.fetch(:models).sum { _1.fetch(:associations).count { |edge| edge[:type] } }
    unresolved = report.fetch(:models).flat_map { _1.fetch(:columns) + _1.fetch(:associations) }.filter_map { _1[:reason] }
    report[:summary][:unresolved] = unresolved.tally
    text = PortableSchema.render(report) + PortableAssociationExtensions.signatures(extensions)
    text += PortableTemporal.signatures(report.fetch(:temporal))
    text += report.fetch(:through_associations).map { PortableThroughAssociations.initial(_1) }.join
    text += PortablePolymorphicAssociations.signatures(report.fetch(:polymorphic_associations))
    codecs = report.values_at(:typed_ids, :money)
    text += PortableCustomAttributes.signatures if codecs.any? { _1.fetch(:fields, []).any? }
    text += PortableTypedIds.signatures(report.fetch(:typed_ids)) + PortableMoney.signatures(report.fetch(:money))
    RBS::Parser.parse_signature(text)
    raise if text.match?(/\buntyped\b/)
    report.merge!(files: files.transform_values { Digest::SHA256.hexdigest(_1) },
                  schema: Digest::SHA256.hexdigest(schema), lock: Digest::SHA256.file("#{root}/Gemfile.lock").hexdigest,
                  rbs: Digest::SHA256.hexdigest(text))
    File.write("#{output}/portable.rbs", text)
    report[:core] = measure(files, "")
    report[:generated] = measure(files, text)
    test_rbs, report[:assertions] = PortableTests.generate(files.select { |path, _| path.start_with?("test/") }, File.read("#{root}/Gemfile.lock"), cache,
      files.select { |path, _| path.start_with?("app/", "lib/") })
    # The contracts that live in folders of their own (contracts/README.md)
    # run between the stages of this chain, each at the place it names. A
    # place that takes no measure is one where no stage reads a measure.
    # The two places here hold the signatures of the test helpers alone.
    contracts = Contracts::Pipeline.new(Contracts.for(lock), root:, files:, lock:, cache:, output:, report:)
    test_rbs, = contracts.stage("assertions", test_rbs, nil) { nil }
    test_rbs, report[:assertion_calls] = PortableAssertionCalls.render(test_rbs, "#{output}/assertion_call_observations.json",
      File.binread("#{root}/Gemfile.lock"), cache)
    if (certificate = report[:assertion_calls].delete(:certificate))
      File.write("#{output}/AssertionCallChecks.lean", certificate)
    end
    test_rbs, = contracts.stage("assertion_calls", test_rbs, nil) { nil }
    test_rbs, report[:cable_assertions] = PortableCableAssertions.render(test_rbs, "#{output}/cable_assertion_observations.json",
      File.binread("#{root}/Gemfile.lock"), cache)
    if (certificate = report[:cable_assertions].delete(:certificate))
      File.write("#{output}/CableAssertionChecks.lean", certificate)
    end
    RBS::Parser.parse_signature(test_rbs)
    File.write("#{output}/tests.rbs", test_rbs)
    report[:testing] = measure(files, text + test_rbs)
    flow, report[:flow] = PortableFlow.render(root, files, report, text + test_rbs)
    report[:flow][:sources] = PortableFlow.rails(File.read("#{root}/Gemfile.lock"), cache)
    RBS::Parser.parse_signature(flow)
    File.write("#{output}/flow.rbs", flow)
    report[:propagated] = measure(files, flow)
    updates, report[:updates] = PortableUpdates.render(files, report, flow, datetime: observation.dig("keyed_queries", "datetime_write") == true)
    report[:updates][:sources] = PortableUpdates.sources(File.read("#{root}/Gemfile.lock"), cache)
    RBS::Parser.parse_signature(updates)
    File.write("#{output}/updates.rbs", updates)
    report[:updated] = measure(files, updates)
    predicates, report[:predicates] = PortablePredicates.render(files, report, updates)
    RBS::Parser.parse_signature(predicates)
    File.write("#{output}/predicates.rbs", predicates)
    report[:linked] = measure(files, predicates)
    source = PortableActions.sources(File.read("#{root}/Gemfile.lock"), cache)
    checked, report[:actions] = PortableActions.annotate(files, report[:models].to_h { |m| [m[:owner], m] }, source)
    report[:dispatched] = checked == files ? report[:linked] : measure(checked, predicates)
    transport = PortableEffects.sources(root, cache)
    effects, report[:effects] = PortableEffects.render(files, report, predicates, transport)
    RBS::Parser.parse_signature(effects)
    File.write("#{output}/effects.rbs", effects)
    report[:commands] = effects == predicates ? report[:dispatched] : measure(checked, effects)
    scalars, report[:scalars] = PortableScalars.render(files, File.read("#{root}/Gemfile.lock"), cache, effects)
    RBS::Parser.parse_signature(scalars)
    File.write("#{output}/scalars.rbs", scalars)
    report[:refined] = scalars == effects ? report[:commands] : measure(checked, scalars)
    constants, report[:constants] = PortableConstants.render(files, report[:models], scalars)
    RBS::Parser.parse_signature(constants)
    File.write("#{output}/constants.rbs", constants)
    report[:declared] = constants == scalars ? report[:refined] : measure(checked, constants)
    objects, report[:objects] = PortableObjects.render(files, constants)
    RBS::Parser.parse_signature(objects)
    File.write("#{output}/objects.rbs", objects)
    report[:constructed] = objects == constants ? report[:declared] : measure(checked, objects)
    narrowed, report[:tallies] = PortableTally.annotate(checked, report[:objects])
    report[:tallied] = narrowed == checked ? report[:constructed] : measure(narrowed, objects)
    numeric, report[:numeric] = PortableNumeric.render(files, report[:objects], objects)
    RBS::Parser.parse_signature(numeric)
    File.write("#{output}/numeric.rbs", numeric)
    report[:parsed] = numeric == objects ? report[:tallied] : measure(narrowed, numeric)
    summarized, report[:numeric][:collections] = PortableNumeric.annotate(narrowed, report[:objects], report[:numeric])
    report[:aggregated] = summarized == narrowed ? report[:parsed] : measure(summarized, numeric)
    formatted, report[:formatting] = PortableFormat.render(files, report[:objects], report[:numeric], numeric)
    RBS::Parser.parse_signature(formatted)
    File.write("#{output}/formatted.rbs", formatted)
    report[:formatted] = formatted == numeric ? report[:aggregated] : measure(summarized, formatted)
    # From here to the application's surface, each stage reads the
    # signatures and the measure of whatever ran before it under one name
    # (`web`, `measured`), and each stage that is a contract has a place
    # after it. So a stage leaves the chain for a folder with its own lines
    # alone, and two neighbours can leave in either order. `stood` keeps
    # the signatures as they stood after each stage, for its probe at the
    # end.
    stood = {}
    web, measured = contracts.stage("formatted", formatted, report[:formatted]) { measure(summarized, _1) }
    report[:parameterized] = measured

    was = web
    web, report[:routes] = PortableRoutes.render(root, files, report, output, web, cache)
    RBS::Parser.parse_signature(web)
    File.write("#{output}/routed.rbs", web)
    stood[:routes] = web
    measured = measure(summarized, web) unless web == was
    web, measured = contracts.stage("routes", web, measured) { measure(summarized, _1) }
    report[:routed] = measured

    was = web
    web, report[:integration] = PortableIntegration.render(File.binread("#{root}/Gemfile.lock"), cache, web, output,
      report.fetch(:assertions), report.fetch(:routes))
    stood[:integration] = web
    measured = measure(summarized, web) unless web == was
    web, measured = contracts.stage("integration", web, measured) { measure(summarized, _1) }

    was = web
    web, report[:controller_tests] = PortableControllerTests.render(File.binread("#{root}/Gemfile.lock"), cache, web,
      report.fetch(:assertions))
    RBS::Parser.parse_signature(web)
    File.write("#{output}/integrated.rbs", web)
    stood[:controller_tests] = web
    measured = measure(summarized, web) unless web == was
    web, measured = contracts.stage("controller_tests", web, measured) { measure(summarized, _1) }
    report[:integrated] = measured

    was = web
    web, report[:cookies] = PortableCookies.render(File.binread("#{root}/Gemfile.lock"), cache, web, output, report)
    RBS::Parser.parse_signature(web)
    File.write("#{output}/cookies.rbs", web)
    stood[:cookies] = web
    measured = measure(summarized, web) unless web == was
    web, measured = contracts.stage("cookies", web, measured) { measure(summarized, _1) }
    report[:with_cookies] = measured

    was = web
    web, report[:cookie_writers] = PortableCookieWriters.render(root, cache, files, report, output, web)
    RBS::Parser.parse_signature(web)
    File.write("#{output}/formatter.rbs", web)
    stood[:cookie_writers] = web
    measured = measure(summarized, web) unless web == was
    web, measured = contracts.stage("cookie_writers", web, measured) { measure(summarized, _1) }
    report[:with_formatter] = measured

    was = web
    web, report[:redirects] = PortableRedirects.render(File.binread("#{root}/Gemfile.lock"), cache, web, output, report, files)
    RBS::Parser.parse_signature(web)
    File.write("#{output}/redirects.rbs", web)
    stood[:redirects] = web
    measured = measure(summarized, web) unless web == was
    web, measured = contracts.stage("redirects", web, measured) { measure(summarized, _1) }
    report[:with_redirects] = measured

    # The stages from here on check copies of the files that they
    # annotated, which no folder contract can hand on yet, so they have
    # no place.
    responses, response_files, report[:controller_responses] = PortableControllerResponses.render(
      files, summarized, web, report, output, File.binread("#{root}/Gemfile.lock"), cache)
    RBS::Parser.parse_signature(responses)
    File.write("#{output}/controller_responses.rbs", responses)
    report[:with_controller_responses] = responses == web ? measured : measure(response_files, responses)
    queries, report[:model_queries] = PortableModelQueries.render(responses, files, report,
      "#{output}/model_query_observations.json", File.binread("#{root}/Gemfile.lock"), cache)
    queries = PortableAssociationExtensions.specialize(queries, extensions, report[:model_queries].fetch(:models, []))
    queries = PortableThroughAssociations.specialize(queries, report.fetch(:through_associations), report[:model_queries].fetch(:models, []))
    response_files = PortableAssociationBlocks.annotate(response_files, report.fetch(:association_blocks))
    queries, response_files, report[:named_scopes] = PortableNamedScopes.render(queries, files, response_files, report[:model_queries])
    queries, response_files, report[:concerns] = PortableConcerns.render(queries, files, response_files, report[:model_queries])
    queries, report[:missing_delegation] = PortableMissingDelegation.render(queries, files, report, report[:model_queries])
    RBS::Parser.parse_signature(queries)
    File.write("#{output}/model_queries.rbs", queries)
    report[:with_model_queries] = queries == responses ? report[:with_controller_responses] : measure(response_files, queries)
    application, report[:application_surface] = PortableApplication.render(root, files, report, output, queries, cache)
    application, = contracts.stage("application_surface", application, nil) { nil }
    application, report[:global_id] = PortableGlobalID.render(application, "#{output}/global_id_observations.json",
      File.binread("#{root}/Gemfile.lock"), cache)
    if (certificate = report[:global_id].delete(:certificate))
      File.write("#{output}/GlobalIDChecks.lean", certificate)
    end
    application, = contracts.stage("global_id", application, nil) { nil }
    application, report[:reader_expressions] = PortableReaderExpressions.render(application, files, report.fetch(:models),
      "#{output}/reader_expression_observations.json", File.binread("#{root}/Gemfile.lock"), cache)
    if (certificate = report[:reader_expressions].delete(:certificate))
      File.write("#{output}/ReaderExpressionChecks.lean", certificate)
    end
    application, report[:library_references] = PortableLibrarySurface.declare(application, output)
    gem_observations = File.file?("#{output}/gem_constant_observations.json") ? JSON.parse(File.binread("#{output}/gem_constant_observations.json")) : {}
    gem_classes = gem_observations["unresolved"] ? [] : gem_observations.fetch("constants", {}).filter_map { |name, row| name if row["kind"] == "class" }
    application, report[:skeletons] = PortableSkeletons.render(files, application, gem_classes)
    application, report[:library_surface] = PortableLibrarySurface.render(application, output)
    application, report[:model_surface] = PortableLibrarySurface.models(application, files, report.fetch(:models), booted_models(output, files))
    application, = contracts.stage("model_surface", application, nil) { nil }
    application, report[:capybara] = PortableCapybara.render(application, files, output, File.binread("#{root}/Gemfile.lock"), cache)
    if (certificate = report[:capybara].delete(:certificate))
      File.write("#{output}/CapybaraChecks.lean", certificate)
    end
    application, = contracts.stage("capybara", application, nil) { nil }
    application, report[:devise] = PortableDevise.render(application, files, root, output, File.binread("#{root}/Gemfile.lock"), cache)
    if (certificate = report[:devise].delete(:certificate))
      File.write("#{output}/DeviseChecks.lean", certificate)
    end
    application, report[:gem_constants] = PortableGemConstants.render(application, "#{output}/gem_constant_observations.json",
      root, File.binread("#{root}/Gemfile.lock"))
    if (certificate = report[:gem_constants].delete(:certificate))
      File.write("#{output}/GemConstantChecks.lean", certificate)
    end
    RBS::Parser.parse_signature(application)
    File.write("#{output}/application_surface.rbs", application)
    report[:with_application] = application == queries ? report[:with_model_queries] : measure(response_files, application)
    application, report[:with_application] = contracts.stage("with_application", application, report[:with_application]) { measure(response_files, _1) }
    loaded, report[:standard_libraries] = loaded_libraries(output)
    # What the loaded classes of those libraries answer beyond the rbs
    # gem's closed declarations, untyped.
    standard, report[:standard_library_surface] = loaded.empty? ? [application, {}] :
      PortableStandardLibraries.render(application, output, required_libraries(files) | loaded)
    File.write("#{output}/standard_libraries.rbs", standard) unless standard == application
    report[:with_standard_libraries] = loaded.empty? ? report[:with_application] : measure(response_files, standard, loaded)
    # The candidates a run named, after every stage sigfactory's own
    # signatures stand on, so those stages are the same with and without.
    hinted, report[:candidates] = Candidates.render(standard, output, loaded)
    report[:with_candidates] = hinted == standard ? report[:with_standard_libraries] : measure(response_files, hinted, loaded)
    File.write("#{output}/candidates.rbs", hinted) unless hinted == standard
    if dependency_bundle
      signature, provenance, observations = DependencyComposition.bundle(dependency_bundle, File.binread("#{root}/Gemfile.lock"), cache)
      combined, composition = DependencyComposition.link(application, signature)
      File.write("#{output}/combined.rbs", combined)
      File.write("#{output}/CompositionChecks.lean", DependencyComposition.certificate(composition))
      report[:with_dependencies] = measure(response_files, combined)
      gaps = DependencyComposition.observed_coverage_gaps(
        report[:with_application].fetch(:diagnostics), report[:with_dependencies].fetch(:diagnostics), observations)
      report[:dependency_composition] = provenance.merge(composition,
        combined_sha256: Digest::SHA256.hexdigest(combined), observed_coverage_gaps: gaps)
    end
    report[:probes] = {
      contracts: contracts.probes,
      routes: PortableRoutes.probe(stood.fetch(:routes), report[:routes]),
      integration: PortableIntegration.probe(stood.fetch(:integration), report[:integration]),
      capybara: PortableCapybara.probe(application, report[:capybara]),
      devise: PortableDevise.probe(application, report[:devise]),
      controller_tests: PortableControllerTests.probe(stood.fetch(:controller_tests), report[:controller_tests]),
      cookies: PortableCookies.probe(stood.fetch(:cookies), report[:cookies]),
      formatter: PortableCookieWriters.probe(stood.fetch(:cookie_writers), report[:cookie_writers]),
      redirects: PortableRedirects.probe(stood.fetch(:redirects), report[:redirects]),
      controller_responses: PortableControllerResponses.probe(responses, report[:controller_responses]),
      model_queries: PortableModelQueries.probe(queries, report[:model_queries]),
      ordered_finders: PortableOrderedFinders.probe(queries, report[:model_queries]),
      primary_abstract_class: PortableModelQueries.probe_primary_abstract(queries, report[:model_queries]),
      relation_iteration: PortableModelQueries.probe_iteration(queries, report[:model_queries]),
      temporal: PortableTemporal.probe(queries, report.fetch(:temporal)),
      validations: PortableValidations.probe(queries, report.fetch(:model_queries)),
      record_factories: PortableRecordFactories.probe(queries, report.fetch(:model_queries)),
      string_builders: PortableStringBuilders.probe(queries, report.fetch(:model_queries)),
      model_enums: PortableModelQueries.probe_enum(queries, report[:model_queries]),
      typed_ids: PortableTypedIds.probe(queries, report[:typed_ids]),
      money: PortableMoney.probe(queries, report[:money]),
      association_extensions: PortableAssociationExtensions.probe(queries, report.fetch(:association_extensions), report[:model_queries].fetch(:models, [])),
      association_blocks: PortableAssociationExtensions.probe(queries, report.fetch(:association_blocks), report[:model_queries].fetch(:models, [])),
      named_scopes: PortableNamedScopes.probe(queries, report.fetch(:named_scopes)),
      concerns: PortableConcerns.probe(queries, report.fetch(:concerns)),
      singular_associations: PortableSingularAssociations.probe(queries, report.fetch(:singular_associations)),
      through_associations: PortableThroughAssociations.probe(queries, report.fetch(:through_associations)),
      polymorphic_associations: PortablePolymorphicAssociations.probe(queries, report.fetch(:polymorphic_associations)),
      missing_delegation: PortableMissingDelegation.probe(queries, report.fetch(:missing_delegation)),
      attribute_aliases: PortableAttributeAliases.probe(queries, report[:model_queries].fetch(:models, [])),
      nested_attributes: PortableNestedAttributes.probe(queries, report[:model_queries].fetch(:models, [])),
      application: PortableApplication.probe(application, report.fetch(:application_surface)),
      application_wrappers: PortableApplication.probe_wrappers(application, report.fetch(:application_surface)),
      included_routes: PortableIncludedRoutes.probe(application, report.fetch(:application_surface)),
      objects: PortableObjects.probe(objects, report[:objects]),
      constants: PortableConstants.probe(constants, report[:constants]),
      scalars: PortableScalars.probe(scalars, report[:scalars]),
      effects: PortableProbes.effects(report, effects),
      actions: PortableActions.probe(checked, scalars, report[:actions]),
      writes: PortableProbes.writes(report, effects), flow: PortableProbes.flow(report, effects),
      tests: PortableProbes.test_bodies(response_files, queries), readers: PortableProbes.readers(report, effects)
    }
    puts report[:probes].inspect
    File.write("#{output}/portable.json", JSON.pretty_generate(report))
    keep_checked(response_files, hinted, "#{output}/checked", loaded)
    puts report[:summary].merge(files: files.size).inspect
    %i[core generated testing propagated updated linked dispatched commands refined declared constructed tallied parsed aggregated formatted parameterized routed integrated with_cookies with_formatter with_redirects with_controller_responses with_model_queries with_application with_standard_libraries].each { |k| puts "#{k} #{report[k].except(:diagnostics)}" if report[k] }
    puts "with_candidates #{report[:with_candidates].except(:diagnostics)}" if report[:candidates][:records]
    puts "with_dependencies #{report[:with_dependencies].except(:diagnostics)}" if dependency_bundle
  end
end

Portable.run(File.realpath(ARGV.fetch(0)), ARGV.fetch(1), ARGV.fetch(2), dependency_bundle: ARGV[3]) if $PROGRAM_NAME == __FILE__

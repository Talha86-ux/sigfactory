# frozen_string_literal: true

# Compare the same source files with core alone and with static readers.
# No target Steepfile, Gemfile, initializers or application RBS are loaded.
require "json"
require "fileutils"
require "tmpdir"
require "rbs"
require_relative "../models/portable_schema"
require_relative "../models/portable_scanned_model"
require_relative "portable_probes"
require_relative "../values/portable_numeric"
require_relative "../web/portable_parameters"
require_relative "../contracts/contracts"
require_relative "../contracts/saved_world"
require_relative "../contracts/impact"
require_relative "../contracts/unsaved_code"
require_relative "portable_skeletons"
require_relative "portable_includers"
require_relative "portable_library_surface"
require_relative "../queries/portable_model_queries"
require_relative "../models/portable_typed_ids"
require_relative "../models/portable_association_extensions"
require_relative "../models/portable_association_blocks"
require_relative "../models/portable_singular_associations"
require_relative "../models/portable_through_associations"
require_relative "../models/portable_polymorphic_associations"
require_relative "../dependencies/dependency_composition"
require_relative "../dependencies/portable_gem_constants"
require_relative "portable_standard_libraries"
require_relative "../signatures/candidates"
require_relative "../../lib/sigfactory/scarp_project"

module Portable
  extend PortableIncluders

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

  # The places before the schema render, each after the stage it is named
  # for. A contract there says what a reader of a model gives
  # (models/portable_scanned_model.rb).
  SCAN_PLACES = %w[scanned typed_ids money temporal association_extensions singular_associations through_associations].freeze

  # The signatures of the models' readers. The stages from the scan to
  # the render each type readers that the scan left: they change the rows
  # of the models, and the render writes the rows after the last of them.
  # What a stage declares beside the readers stands after the render in
  # the order the stages run, so a stage that moves into a folder keeps
  # its place in the text. The column stages come first: an association
  # block reads the codec of a column, and a polymorphic association the
  # type of an id.
  #
  # The block runs the folder contracts of one place on what is declared
  # so far, with the models as scanned and typed so far, and gives what is
  # declared after them. The report gets the row of each stage.
  def self.readers(report, files:, schema:, root:, cache:, output:, observation:)
    rows = report.fetch(:models)
    models = PortableScannedModel.all(rows, files, schema)
    any = ->(stage) { report.fetch(stage).fetch(:fields, []).any? }
    declared = yield("scanned", +"", models)
    report[:typed_ids] = PortableTypedIds.enrich(root, cache, files, rows, "#{output}/typed_id_observations.json")
    declared += PortableCustomAttributes.signatures if any.(:typed_ids)
    declared = yield("typed_ids", declared + PortableTypedIds.signatures(report.fetch(:typed_ids)), models)
    report[:money] = PortableMoney.enrich(root, cache, files, rows, "#{output}/money_observations.json")
    # The typed ids and the money fields read one declaration, written once.
    declared += PortableCustomAttributes.signatures if any.(:money) && !any.(:typed_ids)
    declared = yield("money", declared + PortableMoney.signatures(report.fetch(:money)), models)
    report[:temporal] = PortableTemporal.enrich(root, rows, observation, cache, "#{output}/temporal_postgres_observations.json")
    declared = yield("temporal", declared + PortableTemporal.signatures(report.fetch(:temporal)), models)
    report[:association_extensions] = PortableAssociationExtensions.enrich(files, rows, schema, observation)
    report[:association_blocks] = PortableAssociationBlocks.enrich(files, rows, schema, observation)
    # The named extensions and the blocks are one stage: one writer.
    extensions = report.values_at(:association_extensions, :association_blocks).flatten
    declared = yield("association_extensions", declared + PortableAssociationExtensions.signatures(extensions), models)
    report[:singular_associations] = PortableSingularAssociations.enrich(files, rows, schema, observation)
    declared = yield("singular_associations", declared, models)
    report[:through_associations] = PortableThroughAssociations.enrich(files, rows, observation)
    declared = yield("through_associations", declared + report.fetch(:through_associations).map { PortableThroughAssociations.initial(_1) }.join, models)
    report[:polymorphic_associations] = PortablePolymorphicAssociations.enrich(files, rows, observation)
    declared += PortablePolymorphicAssociations.signatures(report.fetch(:polymorphic_associations))
    text = PortableSchema.render(report) + declared
    RBS::Parser.parse_signature(text)
    text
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
    # Whether the booted copy saw a default scope on the model. The model's
    # text cannot say "none": a concern, a parent class, or a gem can add
    # one. Without a booted copy the row says nothing.
    booted_models(output, files).each do |name, row|
      model = report.fetch(:models).find { _1[:owner] == name }
      model[:default_scoped] = row["default_scoped"] if model && row.key?("default_scoped")
      # The callbacks that can run before the row is written, and where the
      # application defines each method: the walk of the code they reach
      # needs both, and a concern or a gem can add a callback.
      model.merge!(hooks: row["hooks"], defined: row["defined"]) if model && row.key?("hooks")
      # The writers defined above Active Record, when method_missing is absent:
      # the column writer contract leaves those out and types the rest.
      model[:booted_writers] = row["writers"] if model && row.key?("writers") && !row["missing"]
    end
    observation = PortableModelQueries.observation("#{output}/model_query_observations.json", File.binread("#{root}/Gemfile.lock"), cache)
    # The contracts that live in folders of their own (contracts/README.md)
    # run between the stages of this chain, each at the place it names.
    # The first places are before the schema render, where a contract
    # types a reader that the scan left (`readers` above).
    contracts = Contracts::Pipeline.new(Contracts.for(lock), among: Contracts.all, root:, files:, lock:, cache:, output:, report:)
    scanned = Marshal.load(Marshal.dump(report.slice(:base, :models))) if Contracts::Pipeline.impact?
    typed = { files:, schema:, root:, cache:, output:, observation: }
    text = readers(report, **typed) { |place, declared, models| contracts.stage(place, declared, nil, models:) { nil }.first }
    contracts.sheets_written(text)
    # Each contract of those places again, left out, for the measure of
    # what it does (contracts/impact.rb): a reader that it typed is in the
    # render, and the stages after it read what it said.
    (scanned ? SCAN_PLACES.flat_map { contracts.at(_1) } : []).each do |name|
      fresh = Marshal.load(Marshal.dump(scanned))
      contracts.without(name, readers(fresh, **typed) { |place, declared, models| contracts.replay(place, declared, models, name) }, text.dup)
    end
    extensions = report.values_at(:association_extensions, :association_blocks).flatten
    models = report.fetch(:models)
    report[:summary][:columns] = models.sum { _1.fetch(:columns).count { |column| column[:type] } }
    report[:summary][:associations] = models.sum { _1.fetch(:associations).count { |edge| edge[:type] } }
    unresolved = models.flat_map { _1.fetch(:columns) + _1.fetch(:associations) }.filter_map { _1[:reason] }
    report[:summary][:unresolved] = unresolved.tally
    raise if text.match?(/\buntyped\b/)
    report.merge!(files: files.transform_values { Digest::SHA256.hexdigest(_1) },
                  schema: Digest::SHA256.hexdigest(schema), lock: Digest::SHA256.file("#{root}/Gemfile.lock").hexdigest,
                  rbs: Digest::SHA256.hexdigest(text))
    File.write("#{output}/portable.rbs", text)
    report[:core] = measure(files, "")
    report[:generated] = measure(files, text)
    # A place that takes no measure is one where no stage reads a measure.
    # The place here holds the signatures of the test helpers alone: the
    # test case contract (contracts/gems/activesupport/assertions) writes
    # them from nothing.
    test_rbs, = contracts.stage("tests", "", nil, under: text) { nil }
    # The stages from here to `effects` each have a place after them, as
    # the value stages below have, so each can leave the chain for a
    # folder alone. The first place holds the signatures of the models
    # and the test helpers together.
    # The measure before any contract of the place, as a value of its own;
    # the flow contract (contracts/gems/activerecord/flow) runs there.
    report[:testing] = measure(files, text + test_rbs)
    # The flow, update, predicate, action, effect, and value contracts
    # follow one another at this place; the chain keeps the measure after
    # each under its old name. The action contract puts notes in the
    # checked files, and from there the measure reads the files with them
    # (`checked`). The tally and numeric contracts put notes in them too,
    # and the stages after the formatting contract read them as
    # `summarized`.
    formatted, _, summarized = contracts.stage("testing", text + test_rbs, report[:testing], checked: files) { measure(_2, _1) }
    report[:propagated] = contracts.measured("flow") || report[:testing]
    report[:updated] = contracts.measured("updates") || report[:propagated]
    report[:linked] = contracts.measured("predicates") || report[:updated]
    report[:dispatched] = contracts.measured("actions") || report[:linked]
    report[:commands] = contracts.measured("effects") || report[:dispatched]
    report[:refined] = contracts.measured("scalars") || report[:commands]
    report[:declared] = contracts.measured("constants") || report[:refined]
    report[:constructed] = contracts.measured("objects") || report[:declared]
    report[:tallied] = contracts.measured("tally") || report[:constructed]
    # The effect probe at the end reads the signatures as they stood after
    # the effect contract.
    effects = contracts.signatures("effects") || contracts.signatures("predicates")
    report[:parsed] = contracts.measured("numeric_parsers") || report[:tallied]
    report[:aggregated] = contracts.measured("parsed_collections") || report[:parsed]
    report[:formatted] = contracts.measured("formatting") || report[:aggregated]
    # From here to the application's surface, each stage reads the
    # signatures and the measure of whatever ran before it under one name
    # (`web`, `measured`), and each stage that is a contract has a place
    # after it. So a stage leaves the chain for a folder with its own lines
    # alone, and two neighbours can leave in either order.
    web, measured = contracts.stage("formatted", formatted, report[:formatted]) { measure(summarized, _1) }
    report[:parameterized] = contracts.measured("strong_parameters") || report[:formatted]
    report[:routed] = measured

    # The stages from here on check copies of the files that they
    # annotated. The place `routed` hands them on (`checked:`), and the
    # controller response contract (contracts/gems/actionpack/controller_responses)
    # puts its notes in them there.
    responses, report[:with_controller_responses], response_files = contracts.stage("routed", web, measured, checked: summarized) { |text, files| measure(files, text) }
    queries, report[:model_queries] = PortableModelQueries.render(responses, files, report,
      "#{output}/model_query_observations.json", File.binread("#{root}/Gemfile.lock"), cache, contracts)
    # The place where the sheets of the models are written and no stage
    # read them yet: for a contract that writes interfaces of its own
    # from the ones a model got, as the two stages below do.
    queries, _, response_files = contracts.stage("model_sheets", queries, nil, checked: response_files) { nil }
    queries = PortableAssociationExtensions.specialize(queries, extensions, report[:model_queries].fetch(:models, []))
    queries = PortableThroughAssociations.specialize(queries, report.fetch(:through_associations), report[:model_queries].fetch(:models, []))
    response_files = PortableAssociationBlocks.annotate(response_files, report.fetch(:association_blocks))
    # The three stages below read what the model queries wrote, and two of
    # them put notes in the checked files. Each has a place before it, so
    # that each can move into a folder alone and model_queries.rbs keeps
    # its bytes: a contract there runs `after` the place before its stage,
    # or after the contract that took that place's name.
    queries, _, response_files = contracts.stage("queried", queries, nil, checked: response_files) { nil }
    RBS::Parser.parse_signature(queries)
    File.write("#{output}/model_queries.rbs", queries)
    report[:with_model_queries] = queries == responses ? report[:with_controller_responses] : measure(response_files, queries)
    application, = contracts.stage("model_queries", queries, nil) { nil }
    application, report[:library_references] = PortableLibrarySurface.declare(application, output)
    gem_observations = File.file?("#{output}/gem_constant_observations.json") ? JSON.parse(File.binread("#{output}/gem_constant_observations.json")) : {}
    gem_classes = gem_observations["unresolved"] ? [] : gem_observations.fetch("constants", {}).filter_map { |name, row| name if row["kind"] == "class" }
    application, report[:skeletons] = PortableSkeletons.render(files, application, gem_classes)
    associations = PortableLibrarySurface.associations({ has_many: extensions, through: report.fetch(:through_associations) },
      report[:model_queries].dig(:observation, "association_surfaces"))
    application, report[:library_surface] = PortableLibrarySurface.render(application, output, associations)
    application, report[:model_surface] = PortableLibrarySurface.models(application, files, report.fetch(:models), booted_models(output, files), associations)
    # A skeleton above may name a superclass of a gem, which the gem
    # constants declare only below. So the signatures after a contract of
    # this place are not validated alone: application_surface.rbs holds
    # them all and is.
    application, = contracts.stage("model_surface", application, nil,
      open: "a skeleton may name a class that the gem constants declare after this place; application_surface.rbs is validated in its place") { nil }
    application, report[:gem_constants] = PortableGemConstants.render(application, "#{output}/gem_constant_observations.json",
      root, File.binread("#{root}/Gemfile.lock"))
    if (certificate = report[:gem_constants].delete(:certificate))
      File.write("#{output}/GemConstantChecks.lean", certificate)
    end
    RBS::Parser.parse_signature(application)
    File.write("#{output}/application_surface.rbs", application)
    surfaced = application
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
    # The saved world: the last signatures with the class of each model
    # as its saved record, where a contract said what a saved record
    # gives, and with a type of its own for the record that may not be
    # saved yet: `new` gives it, and the code that can run before the row
    # is written reads self as it, by a note in the checked files. The
    # signatures above keep every nil, so the counts above are theirs.
    # Two more checks here, of the classes alone and of the whole second
    # text, tell the errors apart (contracts/saved_world.rb).
    world = Contracts::SavedWorld.of(hinted, contracts.saved_readers)
    unless world.written.empty?
      unsaved = Contracts::SavedWorld.unsaved(world)
      File.write("#{output}/saved_world.rbs", unsaved.text)
      reached = (report.dig(:contracts, :unsaved_callbacks, :reached) || []).map { Contracts::UnsavedCode::Reached.new(**_1) }
      places, unnoted = Contracts::UnsavedCode.places(response_files, reached)
      notes = places.filter_map { |place| unsaved.type_of(place.owner)&.then { { path: place.path, line: place.line, note: "# @type self: #{_1}" } } }
      noted = Contracts.annotated(response_files, notes)
      plain = measure(response_files, world.text, loaded).fetch(:diagnostics)
      groups = Contracts::SavedWorld.groups(report[:with_candidates].fetch(:diagnostics), measure(noted, unsaved.text, loaded).fetch(:diagnostics), plain)
      # An error that only the unsaved type gives says which names lead
      # to it where it sits in the reached code; one with no such names
      # is about a record from `new`. `missed` are the errors of the
      # second group in reached code: the kept nil is real there, and no
      # note could say so.
      at = ->(row) { row.values_at(:path, :line, :column, :id) }
      led = Contracts::UnsavedCode.within(groups.fetch(:unsaved), reached).to_h { [at.(_1), _1] }
      report[:saved_world] = { readers: world.written.size, left: world.left, unsaved_types: unsaved.owners.size,
        constructors: unsaved.constructed.size, constructors_left: unsaved.left, notes:, unnoted:,
        **groups, unsaved: groups.fetch(:unsaved).map { led.fetch(at.(_1), _1) },
        missed: Contracts::UnsavedCode.within(groups.fetch(:second), reached) }
      keep_checked(noted, unsaved.text, "#{output}/saved_world", loaded)
    end
    # What each contract changes in the checker's answer, only when the
    # run asks for it (contracts/impact.rb).
    if Contracts::Pipeline.impact?
      saved = { text: hinted, readers: contracts.saved_readers, diagnostics: report[:with_candidates].fetch(:diagnostics) }
      report[:impact] = Contracts::Impact.measure(contracts, output, saved:) { |text, checked| measure(checked || response_files, text, loaded) }
    end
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
      model_queries: PortableModelQueries.probe(queries, report[:model_queries]),
      temporal: PortableTemporal.probe(queries, report.fetch(:temporal)),
      model_enums: PortableModelQueries.probe_enum(queries, report[:model_queries]),
      typed_ids: PortableTypedIds.probe(queries, report[:typed_ids]),
      money: PortableMoney.probe(queries, report[:money]),
      association_extensions: PortableAssociationExtensions.probe(queries, report.fetch(:association_extensions), report[:model_queries].fetch(:models, [])),
      association_blocks: PortableAssociationExtensions.probe(queries, report.fetch(:association_blocks), report[:model_queries].fetch(:models, [])),
      singular_associations: PortableSingularAssociations.probe(queries, report.fetch(:singular_associations)),
      through_associations: PortableThroughAssociations.probe(queries, report.fetch(:through_associations)),
      polymorphic_associations: PortablePolymorphicAssociations.probe(queries, report.fetch(:polymorphic_associations)),
      nested_attributes: PortableNestedAttributes.probe(queries, report[:model_queries].fetch(:models, [])),
      association_surface: PortableLibrarySurface.probe(surfaced, queries, associations, extensions + report.fetch(:through_associations)),
      effects: PortableProbes.effects(report, effects),
      writes: PortableProbes.writes(report, effects),
      tests: PortableProbes.test_bodies(response_files, queries), readers: PortableProbes.readers(report, effects)
    }
    puts report[:probes].inspect
    File.write("#{output}/portable.json", JSON.pretty_generate(report))
    keep_checked(response_files, hinted, "#{output}/checked", loaded)
    puts report[:summary].merge(files: files.size).inspect
    %i[core generated testing propagated updated linked dispatched commands refined declared constructed tallied parsed aggregated formatted parameterized routed with_controller_responses with_model_queries with_application with_standard_libraries].each { |k| puts "#{k} #{report[k].except(:diagnostics)}" if report[k] }
    puts "with_candidates #{report[:with_candidates].except(:diagnostics)}" if report[:candidates][:records]
    puts "saved_world #{report[:saved_world].transform_values { _1.is_a?(Array) ? _1.size : _1 }}" if report[:saved_world]
    puts "with_dependencies #{report[:with_dependencies].except(:diagnostics)}" if dependency_bundle
  end
end

Portable.run(File.realpath(ARGV.fetch(0)), ARGV.fetch(1), ARGV.fetch(2), dependency_bundle: ARGV[3]) if $PROGRAM_NAME == __FILE__

# frozen_string_literal: true

# The contracts that live in folders of their own: which there are, which
# of them the lock of an application calls for, in which order they run,
# and the one way the pipeline runs each. A contract is added as a folder,
# and no line here or in the pipeline names it. README.md beside this file
# has the layout and the file names.
#
# Boundary: this file knows the layout and the order. It knows no gem and
# no Lean, and nothing of what a contract writes or proves.

require "json"
require "fileutils"
require "rbs"
require_relative "contract"
require_relative "../pipeline/together"

module Contracts
  ROOT = __dir__

  # The places of the pipeline where folder contracts run, by the name of
  # the stage whose signatures they read. A contract names one with `after`, or
  # the name of another folder contract; with no `after` it runs at the last
  # place, where every earlier stage is declared.
  #
  # A stage that is still a module of an area directory has a place after
  # it, named as the stage, so the contract that runs next can move into a
  # folder before the stage does. When the stage moves too, its contract
  # takes the name: the place goes from this list and from the chain in
  # pipeline/chain.rb in the same change. One name a line, so two
  # sessions that take two places out change two lines.
  #
  # The first places are before the schema render, where no reader of a
  # model is written yet: a contract there says what a reader gives, on
  # the models as the scan read them (models/portable_scanned_model.rb).
  #
  # A place goes only where nothing but contracts runs between it and the
  # place before, and no stage hands on a new form at it. Each place here
  # stays, for what it hands on that the place before does not:
  #
  # - scanned: the models as the scan read them, before the schema render.
  # - tests: no signatures, with the models' signatures below (`under:`),
  #   for the signatures of the test helpers alone.
  # - testing: the models' and the test helpers' signatures together, and
  #   the checked files, which its contracts put notes in.
  # - routed: the checked files with the notes of the testing place, which
  #   the controller response contract puts notes in.
  # - model_keys, model_members: the sheets of the models, inside the model
  #   query stage.
  # - model_sheets: the signatures and the checked files after the model
  #   queries, for a contract that writes interfaces of its own from the
  #   ones a model got.
  # - model_queries: the signatures after the model queries, before the
  #   library surface.
  # - model_surface: the skeletons and the library and model surfaces,
  #   before the gem constants declare a superclass they name (`open:`).
  # - with_application: everything the chain writes.
  PLACES = %w[
    scanned
    tests
    testing
    routed
    model_keys
    model_members
    model_sheets
    model_queries
    model_surface
    with_application
  ].freeze

  Refused = Class.new(StandardError)

  # What a contract's render gets: the application's root, its checked
  # files by path, the text of its Gemfile.lock, the folder of locked gem
  # archives, the run's output folder, the contract's own folder in it, the
  # report of the stages before it, and the signatures written so far.
  # `checked` is the files as the checker reads them at the contract's
  # place, with the notes of the stages and contracts before, or nil at a
  # place that hands none on. `models` is each model at a place that
  # hands the models on, or nil: as the scan read it before the schema
  # render, and as its sheet in the model query stage.
  Run = Struct.new(:root, :files, :lock, :cache, :output, :folder, :report, :text, :checked, :models, keyword_init: true)

  # The files with each note at the end of its line. A note is a comment,
  # so no line and no column of the code moves.
  def self.annotated(files, annotations)
    copies = files.dup
    annotations.group_by { _1.fetch(:path) }.each do |path, notes|
      lines = copies.fetch(path).lines
      notes.each { |note| lines.fetch(note.fetch(:line) - 1).sub!(/(?=\r?\n|\z)/, " #{note.fetch(:note)}") }
      copies[path] = lines.join
    end
    copies
  end

  # The folder of one contract. gem is nil for a rule about the shape of
  # any application's code.
  Folder = Struct.new(:name, :gem, :folder, keyword_init: true) do
    def source = File.join(folder, "#{name}.rb")

    def constant = name.split("_").map(&:capitalize).join

    # The Lean model, named as Lean imports it.
    def model
      path = File.join(folder, "#{constant}.lean")
      path if File.file?(path)
    end

    # Whether the model prints cases for the conformance to run.
    def cases? = !model.nil? && File.read(model).match?(/^def main\b/)

    def conformance
      path = File.join(folder, "#{name}_conformance.rb")
      path if File.file?(path)
    end

    # Whether the conformance boots the application as every conformance of
    # its kind does, and does nothing before that boot but load the form and
    # define its own modules: "memory" for `database: :memory`, "plain" for
    # no database, or nil. Such a conformance can run in a child forked from
    # a process that booted once (dependencies/conformance_server.rb). Any
    # other line before the call, a keyword that is not a literal, or a
    # second call reads as nil, and the conformance boots alone.
    def boots
      path = conformance or return nil
      require "prism"
      statements = Prism.parse_file(path).value.statements.body
      runs = statements.each_index.select { |index| Folder.run_call?(statements[index]) }
      return nil unless runs.size == 1
      before = statements.first(runs.first)
      return nil unless before.all? { Folder.form?(_1) || Folder.definition?(_1) } && before.count { Folder.form?(_1) } == 1
      keywords = Array(statements[runs.first].arguments&.arguments).grep(Prism::KeywordHashNode).flat_map(&:elements)
      options = keywords.to_h do |pair|
        return nil unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
        [pair.key.unescaped, pair.value]
      end
      return nil unless (options.keys - %w[database plan]).empty?
      database = options["database"]
      return "plain" unless database
      "memory" if database.is_a?(Prism::SymbolNode) && database.unescaped == "memory"
    end

    def self.run_call?(node)
      node.is_a?(Prism::CallNode) && node.name == :run && node.block && node.receiver&.slice == "Contracts::Conformance"
    end

    def self.form?(node)
      node.is_a?(Prism::CallNode) && node.name == :require_relative && node.receiver.nil? &&
        node.arguments&.arguments&.first.then { _1.is_a?(Prism::StringNode) && _1.unescaped.end_with?("/conformance") }
    end

    # A module or class of the conformance's own, which loads nothing.
    def self.definition?(node)
      return false unless node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode)
      nodes = [node]
      until nodes.empty?
        current = nodes.pop
        return false if current.is_a?(Prism::CallNode) && %i[require require_relative load autoload].include?(current.name)
        nodes.concat(current.compact_child_nodes)
      end
      true
    end

    # Whether the constant of the contract is one of Ruby's own at the top
    # level, of the core or the standard library. Inside `module Contracts`
    # the contract would hide it from every file loaded after it. A gem's
    # constant is not asked about: a process that runs a conformance on
    # the target's bundle loads the gem first, and its contract is named
    # after it (`Capybara`, `Devise`). Ruby 4 defines Set in C and gives its
    # place as `["ruby", 0]`, the name Ruby gives to what it defines while
    # it starts, so that place is Ruby's own too.
    def ruby_constant?
      return false unless Object.const_defined?(constant, false)
      file, = Object.const_source_location(constant)
      file.nil? || file == "ruby" || file.start_with?("<internal:", RbConfig::CONFIG.fetch("rubylibdir"))
    end

    def implementation
      raise Refused, "Contracts::#{constant} would hide Ruby's ::#{constant} inside module Contracts: name the contract #{name} by what it types" if ruby_constant?
      require source
      raise Refused, "#{source} defines no Contracts::#{constant}" unless Contracts.const_defined?(constant, false)
      written = Contracts.const_get(constant, false)
      raise Refused, "Contracts::#{constant} does not inherit from Contracts::Contract" unless written.is_a?(Class) && written < Contracts::Contract
      # What every contract has, asked when it loads and not in the middle of a run.
      raise Refused, "Contracts::#{constant} says nothing with `about`" unless written.about
      raise Refused, "Contracts::#{constant} has no `write`" unless written.respond_to?(:write)
      own = "#{name}_conformance"
      raise Refused, "#{folder} holds #{own}.rb, and Contracts::#{constant} does not name it with `observed_by`" if conformance && !written.observers.include?(own)
      raise Refused, "Contracts::#{constant} names #{own} with `observed_by`, and #{folder} holds no #{own}.rb" if !conformance && written.observers.include?(own)
      raise Refused, "Contracts::#{constant} says where a conformance runs, and #{folder} holds no #{own}.rb" if !conformance && written.conformance_gems
      # An application's bundle need not hold sqlite3 (one on Postgres
      # alone does not), and `database: :memory` opens SQLite in the
      # application it boots, so such a run stops on the first model. Read
      # what the application holds with no database, and keep the records
      # the conformance makes for the shop.
      if written.conformance_gems == :application && conformance && File.read(conformance).match?(/\bdatabase:\s*:memory\b/)
        raise Refused, "#{own} runs on the application and asks for a database in memory, which an application without sqlite3 in its bundle cannot open: " \
                       "read the application with no database, and make records in a conformance on the shop"
      end
      written
    end

    def after = implementation.after
  end

  # A name is a file name, a Ruby constant, a Lean module and the name of a
  # conformance in the evidence, so it is one plain word list.
  NAME = /\A[a-z][a-z0-9]*(?:_[a-z0-9]+)*\z/

  def self.all(root = ROOT)
    of_gems = Dir[File.join(root, "gems", "*", "*", "")].map do |folder|
      Folder.new(name: File.basename(folder), gem: File.basename(File.dirname(folder)), folder: folder.chomp("/"))
    end
    of_shapes = Dir[File.join(root, "shapes", "*", "")].map do |folder|
      Folder.new(name: File.basename(folder), gem: nil, folder: folder.chomp("/"))
    end
    list = (of_gems + of_shapes).sort_by(&:name)
    list.each do |contract|
      raise Refused, "#{contract.folder}: a contract is named in lower case with underscores" unless contract.name.match?(NAME)
      raise Refused, "#{contract.folder} holds no #{contract.name}.rb" unless File.file?(contract.source)
    end
    # Two gems may not share a name: the evidence of a conformance and the
    # folder of the output are named after the contract alone.
    twice = list.group_by(&:name).select { _2.size > 1 }
    raise Refused, "two contracts are named #{twice.keys.first}: #{twice.values.first.map(&:folder).join(', ')}" unless twice.empty?
    list
  end

  # The Lean models that the certificate of a contract needs, in the order
  # Lean builds them: the models of the contracts it names with
  # `certifies_with`, then its own, each after the shared files under
  # shared/ that it imports.
  def self.models(contract, contracts = all)
    others = contract.implementation.certified_with.map do |name|
      other = contracts.find { _1.name == name }
      raise Refused, "#{contract.name} certifies with #{name}, which is no contract here with a Lean model" unless other&.model
      other.model
    end
    [*others, contract.model].compact.flat_map { [*shared(_1), _1] }.uniq
  end

  # Lean files that any model may import by their bare name.
  SHARED = File.join(ROOT, "shared")

  # The shared files a Lean file imports, nearest last, each after the ones
  # it imports itself. An import of no shared file is Lean's own, or names
  # a model that the head declares with `certifies_with`.
  def self.shared(model)
    File.read(model).scan(/^import (\w+)\s*$/).flatten.flat_map do |name|
      path = File.join(SHARED, "#{name}.lean")
      File.file?(path) ? [*shared(path), path] : []
    end.uniq
  end

  # The gems of a Gemfile.lock: each spec line sits four spaces deep.
  def self.locked(lock) = lock.scan(/^ {4}([A-Za-z0-9][\w.-]*) \(/).flatten.uniq

  # The contracts an application with this lock gets: every rule of
  # shape, and the contracts of the gems its lock holds.
  def self.for(lock, root = ROOT)
    gems = locked(lock)
    all(root).select { _1.gem.nil? || gems.include?(_1.gem) }
  end

  # The contracts in the order they run, by place. A contract runs after
  # the one it names; two that name the same one run by name.
  #
  # `among` is every contract there is, where `contracts` are the ones an
  # application gets. The order is that of all of them, so a contract
  # keeps its place when the one it names is of a gem the application
  # does not lock: a contract of one gem may run after a contract of
  # another.
  def self.ordered(contracts, places = PLACES, among: contracts)
    chosen = contracts
    contracts = among
    by_place = places.to_h { [_1, []] }
    names = contracts.map(&:name)
    # A contract that follows such a name would run twice, or not at all.
    both = names & places
    raise Refused, "#{both.first} is a contract and a place of the pipeline: take the place out of PLACES and out of pipeline/chain.rb" unless both.empty?
    contracts.each do |contract|
      known = places.include?(contract.after) || names.include?(contract.after)
      raise Refused, "#{contract.name} runs after #{contract.after}, which is no place of the pipeline (#{places.join(', ')}) and no contract here" unless known
    end
    places.each do |place|
      reached = [place]
      loop do
        ready = contracts.select { reached.include?(_1.after) && !by_place.fetch(place).include?(_1) }
        break if ready.empty?
        by_place.fetch(place).concat(ready.sort_by(&:name))
        reached = ready.map(&:name)
      end
    end
    left = contracts - by_place.values.flatten
    raise Refused, "these contracts wait for each other: #{left.map(&:name).join(', ')}" unless left.empty?
    by_place.transform_values { _1 & chosen }
  end

  # One run of the folder contracts of an application, held by the
  # pipeline between its stages.
  class Stages
    # `among` is every contract there is, which the order is taken from.
    def initialize(contracts, root:, files:, lock:, cache:, output:, report:, among: contracts)
      @order = Contracts.ordered(contracts, among:)
      @base = { root:, files:, lock:, cache:, output: }
      @report = report
      @report[:contracts] = {}
      @signatures = {}
      @report[:measures] = {}
      @checked = {}
      @staged = []
      @sheeted = []
      @saved = []
      @impact = {}
    end

    # With SIGFACTORY_CONTRACT_IMPACT set, the pipeline keeps, for each
    # contract, the signatures and the checked files before it and after
    # it, and measures each pair at its end (pipeline/impact.rb). Off, it keeps
    # nothing and no output changes.
    def self.impact? = !ENV.fetch("SIGFACTORY_CONTRACT_IMPACT", "").empty?

    # The texts kept for each contract, by its name: what pipeline/impact.rb
    # measures.
    attr_reader :impact

    # Runs the contracts of one place on the signatures of that stage.
    # Gives the signatures after the last of them and the measure after
    # the last that changed something, or the measure handed in when none
    # did: the block measures a text, and is not asked when a contract
    # changed neither the text nor a checked file. The stage after the
    # place takes that measure as it is, so a contract that adds nothing,
    # or one the lock leaves out, moves no count. Each measure is also in
    # the report under its contract's name (`report[:measures]`), apart
    # from the contract's own report, for a reader of the counts between
    # stages.
    #
    # `open:` says why the signatures at this place do not stand by
    # themselves, such as a superclass that a later stage declares. The
    # folder of each contract there holds the reason in a file `open`,
    # and the pipeline validates the text that closes them in their
    # place.
    #
    # `checked:` hands on the files as the checker reads them at this
    # place, for a contract that puts a note for the checker in one
    # (`page.annotate`). The block then gets those files with the notes
    # as its second argument, and they are the third value given back.
    #
    # `models:` hands on each model (`page.models`): before the schema
    # render the model as the scan read it, where a contract says what a
    # reader gives, and in the model query stage its sheet, where a
    # contract puts keys and members. The chain writes the models into
    # the signatures after the last such place. So the signatures of a
    # contract of this place are not whole until the chain says what it
    # wrote (`sheets_written`).
    #
    # `under:` is the text the checker reads below the signatures of this
    # place, where the place starts from none: the measure of what a
    # contract does reads it too (pipeline/impact.rb).
    def stage(place, text, measured, open: nil, checked: nil, models: nil, under: "")
      @staged << place
      handed = !checked.nil?
      @order.fetch(place).each do |contract|
        before = checked
        folder = File.join(@base.fetch(:output), "contracts", contract.name)
        FileUtils.mkdir_p(folder)
        File.write(File.join(folder, "open"), "#{open}\n") if open
        written, report = contract.implementation.render(Run.new(**@base, folder:, report: @report, text:, checked:, models:))
        @sheeted << contract if models
        RBS::Parser.parse_signature(written)
        File.write(File.join(folder, "signature.rbs"), written)
        File.write(File.join(folder, "report.json"), JSON.pretty_generate(report))
        @report[:contracts][contract.name.to_sym] = report
        @signatures[contract] = written
        @saved.concat(report[:saved].map { _1.merge(contract: contract.name) }) if report[:saved]
        notes = report[:annotations]
        checked = Contracts.annotated(checked, notes) if notes
        @checked[contract.name] = checked if handed
        unless written == text && !notes
          measured = yield(written, checked)
          # A place that takes no measure gives nil, which is no count.
          @report[:measures][contract.name.to_sym] = measured unless measured.nil?
        end
        @impact[contract.name] = { place:, before: under + text, after: under + written, files_before: before, files_after: checked } if Stages.impact?
        text = written
      end
      handed ? [text, measured, checked] : [text, measured]
    end

    # The signatures with the sheets of the models written into them.
    # They are the signatures of each contract that ran at a place with
    # sheets since the last call: its examples and its certificate read
    # what the checker reads, and a member on a sheet is no signature yet.
    def sheets_written(text)
      RBS::Parser.parse_signature(text)
      @sheeted.each do |contract|
        File.write(File.join(@base.fetch(:output), "contracts", contract.name, "signature.rbs"), text)
        @signatures[contract] = text
      end
      @sheeted = []
    end

    # The signatures of a place with sheets as they would be without one
    # of its contracts: each other contract renders again on the sheets
    # handed in, and nothing is written to its folder or the report. The
    # members a contract puts on the sheets reach the signatures only
    # when the chain writes them, so the chain gives back the text without
    # the contract (`without`) for pipeline/impact.rb to measure.
    def replay(place, text, models, skip)
      @order.fetch(place).each do |contract|
        next if contract.name == skip
        folder = File.join(@base.fetch(:output), "contracts", contract.name)
        text, = contract.implementation.render(Run.new(**@base, folder:, report: @report, text:, checked: nil, models:))
      end
      text
    end

    # The names of the contracts that run at one place.
    def at(place) = @order.fetch(place).map(&:name)

    # The chain's signatures without one contract of a place with sheets,
    # and with it: the texts pipeline/impact.rb measures for that contract.
    def without(name, text, full)
      @impact.fetch(name).merge!(before: text, after: full, files_before: nil, files_after: nil)
    end

    # What each reader gives once its record is saved, as the contracts
    # of this run said it (`page.when_saved`), each with its contract's
    # name: what the saved world is written from (pipeline/saved_world.rb).
    def saved_readers = @saved

    # The signatures as they stood after one contract, or nil where the
    # contract did not run: for a stage of the chain that reads them in
    # the middle of a place.
    def signatures(name) = @signatures.find { |contract, _| contract.name == name }&.last

    # The checked files as they stood after one contract, with its notes
    # and the notes before it, or nil where the contract did not run at a
    # place that hands files on: for a reader in the middle of a place,
    # where the place gives the files after its last contract.
    def checked(name) = @checked[name]

    # How many calls each contract's probe saw refused, by contract. A
    # probe checks a small class against the signatures as they stood
    # after its contract, and raises when the refusals are not the ones it
    # expects. A probe that takes a third argument gets the checked files
    # as they stood after its contract, with its notes, for a use that
    # must stand inside the application's own code.
    def probes
      # A place that the chain never reached would leave its contracts out
      # of the run without a word.
      missed = @order.reject { |place, contracts| contracts.empty? || @staged.include?(place) }
      raise Refused, "the pipeline ran no contract at #{missed.keys.join(', ')}: #{missed.values.flatten.map(&:name).join(', ')}" unless missed.empty?
      raise Refused, "the chain did not say what it wrote from the sheets of the models, which #{@sheeted.map(&:name).join(', ')} put members on" unless @sheeted.empty?
      # The probes read none of each other's answers (Pipeline::Together).
      jobs = @signatures.map do |contract, text|
        lambda do
          implementation = contract.implementation
          part = @report[:contracts].fetch(contract.name.to_sym)
          if !implementation.respond_to?(:probe) then 0
          elsif implementation.method(:probe).arity == 3 then implementation.probe(text, part, @checked.fetch(contract.name))
          else implementation.probe(text, part)
          end
        end
      end
      @signatures.keys.map { _1.name.to_sym }.zip(::Pipeline::Together.run(jobs)).to_h
    end
  end
end

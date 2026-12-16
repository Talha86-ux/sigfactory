# frozen_string_literal: true

# Holds the layout to its promises on made-up folders: a contract is found
# by its folder alone, a gem's contract is left out when the lock lacks the
# gem, the order follows what each contract names, and each runs the same
# way. The last test loads the real folders.

require "minitest/autorun"
require "tmpdir"
require_relative "contracts"
require_relative "index"
require_relative "../queries/portable_model_sheet"
require_relative "../models/portable_scanned_model"
require_relative "../pipeline/models"

class ContractsTest < Minitest::Test
  LOCK = "GEM\n  remote: https://rubygems.org/\n  specs:\n    parcel_post (1.2.0)\n      rack (>= 2)\n    rack (3.0.0)\n"

  # A root with one contract a path, such as "gems/parcel_post/stamp_reader"
  # or "shapes/plain_reader", each with the body its class gets after the
  # sentence every contract has.
  def root(table = nil, about: %(    about "A made-up contract."\n), **written)
    contracts = table || written
    dir = Dir.mktmpdir
    Minitest.after_run { FileUtils.remove_entry(dir) }
    contracts.each do |path, body|
      name = File.basename(path)
      FileUtils.mkdir_p(File.join(dir, path))
      constant = name.split("_").map(&:capitalize).join
      File.write(File.join(dir, path, "#{name}.rb"), "module Contracts\n  class #{constant} < Contract\n#{about}#{body}\n  end\nend\n")
    end
    dir
  end

  WRITE = "    def self.write(page)\n      page.add(\"class ::%s\\nend\\n\")\n      page.note(seen: page.report.keys)\n    end"
  # A contract that writes nothing, with what its head says before it.
  def idle(head = nil) = [head, "    def self.write(page) = nil"].compact.join("\n")

  def test_a_contract_is_found_by_its_folder
    dir = root("gems/parcel_post/stamp_reader" => "", "gems/rack/body_reader" => "", "shapes/plain_reader" => "")
    File.write(File.join(dir, "gems/rack/body_reader/BodyReader.lean"), "")
    found = Contracts.all(dir)
    assert_equal %w[body_reader plain_reader stamp_reader], found.map(&:name)
    assert_equal ["rack", nil, "parcel_post"], found.map(&:gem)
    assert_equal [File.join(dir, "gems/rack/body_reader/BodyReader.lean"), nil, nil], found.map(&:model)
  end

  def test_a_contract_of_a_gem_the_lock_does_not_hold_is_left_out
    dir = root("gems/parcel_post/stamp_lookup" => "", "gems/courier/route_lookup" => "", "shapes/plain_lookup" => "")
    assert_equal %w[plain_lookup stamp_lookup], Contracts.for(LOCK, dir).map(&:name)
    # A gem that another gem only asks for is no spec of the lock.
    assert_equal %w[parcel_post rack], Contracts.locked(LOCK)
    assert_equal %w[plain_lookup], Contracts.for("GEM\n  specs:\n    courier_tools (1.0)\n      courier\n", dir).map(&:name)
  end

  def test_a_folder_that_cannot_be_a_contract_is_refused
    twice = root("gems/parcel_post/stamp_count" => "", "gems/rack/stamp_count" => "")
    assert_match(/two contracts are named stamp_count/, assert_raises(Contracts::Refused) { Contracts.all(twice) }.message)
    empty = root({})
    FileUtils.mkdir_p(File.join(empty, "shapes/plain_count"))
    assert_match(/holds no plain_count\.rb/, assert_raises(Contracts::Refused) { Contracts.all(empty) }.message)
    named = root({})
    FileUtils.mkdir_p(File.join(named, "shapes/PlainCount"))
    assert_match(/lower case/, assert_raises(Contracts::Refused) { Contracts.all(named) }.message)
    other = root("shapes/plain_total" => "")
    File.write(File.join(other, "shapes/plain_total/plain_total.rb"), "module Contracts\n  module SomethingElse\n  end\nend\n")
    assert_match(/defines no Contracts::PlainTotal/, assert_raises(Contracts::Refused) { Contracts.ordered(Contracts.all(other)) }.message)
  end

  # A contract named as a constant of Ruby would hide it inside module
  # Contracts, so it is refused before its file loads.
  def test_a_contract_named_as_a_constant_of_ruby_is_refused
    %w[string time numeric set].each do |name|
      dir = root("shapes/#{name}" => WRITE % "Stamp")
      message = assert_raises(Contracts::Refused) { Contracts.all(dir).each(&:implementation) }.message
      assert_match(/would hide Ruby's ::#{name.capitalize} inside module Contracts: name the contract #{name} by what it types/, message)
      refute Contracts.const_defined?(name.capitalize, false)
    end
  end

  # What a contract class must have is asked when it loads.
  def test_a_class_that_is_no_whole_contract_is_refused
    refusal = ->(dir) { assert_raises(Contracts::Refused) { Contracts.all(dir).each(&:implementation) }.message }
    assert_match(/PlainSilent says nothing with `about`/, refusal.call(root({ "shapes/plain_silent" => WRITE % "Silent" }, about: "")))
    assert_match(/PlainIdle has no `write`/, refusal.call(root("shapes/plain_idle" => "")))
    unnamed = root("shapes/plain_watch" => WRITE % "Watch")
    File.write(File.join(unnamed, "shapes/plain_watch/plain_watch_conformance.rb"), "")
    assert_match(/does not name it with `observed_by`/, refusal.call(unnamed))
    absent = root("shapes/plain_claim" => "    observed_by \"plain_claim_conformance\"\n#{WRITE % 'Claim'}")
    assert_match(/holds no plain_claim_conformance\.rb/, refusal.call(absent))
    # A conformance of another contract can observe this one too.
    other = root("shapes/plain_guest" => "    observed_by \"stamp_conformance\"\n#{WRITE % 'Guest'}")
    assert_equal ["stamp_conformance"], Contracts.all(other).first.implementation.observers
    away = root("shapes/plain_away" => "    observed_by \"stamp_conformance\", on: :target\n#{WRITE % 'Away'}")
    assert_match(/says where a conformance runs, and .* holds no plain_away_conformance\.rb/, refusal.call(away))
  end

  # The contract says whose gems its conformance runs on, and the list
  # hands that to the script that runs it.
  def test_a_conformance_can_ask_for_the_gems_of_the_target
    dir = root("shapes/plain_far" => "    observed_by \"plain_far_conformance\", on: :target\n#{WRITE % 'Far'}",
               "shapes/plain_near" => "    observed_by \"plain_near_conformance\"\n#{WRITE % 'Near'}")
    %w[plain_far plain_near].each { File.write(File.join(dir, "shapes/#{_1}/#{_1}_conformance.rb"), "") }
    far, near = Contracts.all(dir).map(&:implementation)
    assert_equal [:target, nil], [far.conformance_gems, near.conformance_gems]
    assert_match(/on: :target/, assert_raises(ArgumentError) { far.observed_by("x", on: :moon) }.message)
  end

  def test_a_conformance_can_ask_for_the_locked_archives
    dir = root("shapes/plain_alone" => "    observed_by \"plain_alone_conformance\", on: :archives\n#{WRITE % 'Alone'}")
    File.write(File.join(dir, "shapes/plain_alone/plain_alone_conformance.rb"), "")
    assert_equal :archives, Contracts.all(dir).first.implementation.conformance_gems
  end

  # A conformance runs in a child of a booted server only when it does
  # nothing before its boot that a conformance booted alone would do
  # before it, and boots as the others of its kind do.
  def test_a_conformance_that_boots_as_its_kind_does_can_share_the_boot
    dir = root("shapes/plain_shared" => "    observed_by \"plain_shared_conformance\"\n#{WRITE % 'Shared'}")
    path = File.join(dir, "shapes/plain_shared/plain_shared_conformance.rb")
    folder = Contracts.all(dir).first
    form = %(require_relative "../../../conformance"\n)
    {
      %(#{form}Contracts::Conformance.run("plain_shared", database: :memory, plan: :required) { }\n) => "memory",
      %(#{form}module Own; Cents = Struct.new(:cents); end\nContracts::Conformance.run("plain_shared") { }\n) => "plain",
      %(#{form}Contracts::Conformance.run("plain_shared", application: false) { }\n) => nil,
      %(#{form}Contracts::Conformance.run("plain_shared", database: :postgres, application: false) { }\n) => nil,
      %(#{form}Contracts::Conformance.run("plain_shared", on: :archives) { }\n) => nil,
      %(#{form}require "parcel_post"\nContracts::Conformance.run("plain_shared") { }\n) => nil,
      %(#{form}module Own; require "parcel_post"; end\nContracts::Conformance.run("plain_shared") { }\n) => nil,
      %(Contracts::Conformance.run("plain_shared") { }\n) => nil,
      %(#{form}Contracts::Conformance.run("plain_shared", **OPTIONS) { }\n) => nil,
      %(#{form}Contracts::Conformance.run("plain_shared") { }\nContracts::Conformance.run("plain_shared") { }\n) => nil
    }.each do |text, kind|
      File.write(path, text)
      kind ? assert_equal(kind, folder.boots, text) : assert_nil(folder.boots, text)
    end
  end

  # What only the application's own code can answer is observed in the
  # application of the run, and the list hands that to the script.
  def test_a_conformance_can_ask_for_the_application_of_the_run
    dir = root("shapes/plain_home" => "    observed_by \"plain_home_conformance\", on: :application\n#{WRITE % 'Home'}")
    File.write(File.join(dir, "shapes/plain_home/plain_home_conformance.rb"), "")
    assert_equal :application, Contracts.all(dir).first.implementation.conformance_gems
    assert_match(/- Conformance: runs on the application of the run, booted in its test environment/, Contracts::Index.text(Contracts.all(dir)))
    File.write(File.join(dir, "shapes/plain_home/plain_home_conformance.rb"), %(Contracts::Conformance.run("plain_home", database: :memory) { }\n))
    refused = assert_raises(Contracts::Refused) { Contracts.all(dir).first.implementation }
    assert_match(/plain_home_conformance runs on the application and asks for a database in memory/, refused.message)
  end

  # A question can be about many files: a pattern gives the block every
  # file it matches. A link out of the application is not its file.
  def test_a_contract_asks_about_every_file_of_a_pattern
    body = <<~'RUBY'
          asks("app/parcels/**/*.rb") { |texts| texts.transform_values { _1.scan(/stamp :(\w+)/).flatten } }
          asks("config/linked.rb") { |text| text }
    RUBY
    asker = Contracts.all(root("shapes/plain_reader" => "#{body}#{WRITE % 'Reader'}")).first.implementation
    Dir.mktmpdir do |app|
      Dir.mktmpdir do |elsewhere|
        FileUtils.mkdir_p([File.join(app, "app/parcels/far"), File.join(app, "config")])
        File.write(File.join(app, "app/parcels/near.rb"), "stamp :red\n")
        File.write(File.join(app, "app/parcels/far/away.rb"), "stamp :blue\nstamp :green\n")
        File.write(File.join(elsewhere, "outside.rb"), "stamp :black\n")
        File.symlink(File.join(elsewhere, "outside.rb"), File.join(app, "config/linked.rb"))
        asked = asker.asked(app)
        assert_equal({ "app/parcels/far/away.rb" => %w[blue green], "app/parcels/near.rb" => %w[red] }, asked.fetch("app/parcels/**/*.rb"))
        assert_nil asked.fetch("config/linked.rb")
        File.symlink(File.join(elsewhere, "outside.rb"), File.join(app, "app/parcels/linked.rb"))
        assert_match(%r{asks about app/parcels/linked.rb, which leads out of the application}, assert_raises(RuntimeError) { asker.asked(app) }.message)
      end
    end
  end

  # A part of a contract can stand on lines of its own. The contract
  # writes without them, and says which parts stood.
  def test_a_part_of_a_contract_stands_on_lines_of_its_own
    body = <<~'RUBY'
          stands_on "parcel_post", { "lib/parcel_post/stamp.rb" => ["def code"] }, part: :stamps
          stands_on "parcel_post", "lib/parcel_post/seal.rb" => ["def wax"], part: :seals
          def self.write(page)
            page.add("class ::Parted\nend\n")
            page.add("class ::Stamped\nend\n") if page.part?(:stamps)
            page.add("class ::Sealed\nend\n") if page.part?(:seals)
            page.part?(:ribbons) if page.report[:ask_for_another]
          end
    RUBY
    dir = root("shapes/plain_parted" => body)
    parted = Contracts.all(dir).first.implementation
    assert_empty parted.premises
    assert_equal %i[stamps seals], parted.parts.keys
    held = { "lib/parcel_post/stamp.rb" => { "gem" => "parcel_post-1.0", "sha256" => "0" * 64, "lines" => [1] } }
    # The made-up lock holds the stamp's line and not the seal's.
    parted.define_singleton_method(:evidence) do |files, _lock, _cache|
      next {} if files.empty?
      files.dig("parcel_post", "lib/parcel_post/stamp.rb") && held.dup
    end
    assert_equal held, parted.sources(LOCK, "/cache")
    assert_equal [[:stamps], held], parted.plan(LOCK, "/cache").values_at(:parts, :sources)
    run = ->(report) { Contracts::Run.new(root: "/app", files: {}, lock: LOCK, cache: "/cache", folder: "/none", report:, text: "") }
    text, report = parted.render(run.({}))
    assert_equal "class ::Parted\nend\nclass ::Stamped\nend\n", text
    assert_equal [[:stamps], held], report.values_at(:parts, :sources)
    assert_match(/PlainParted has no part named ribbons/, assert_raises(ArgumentError) { parted.render(run.({ ask_for_another: true })) }.message)
    assert_includes Contracts::Index.text(Contracts.all(dir)), "- Its part `stamps` stands on parcel_post: 1 line of 1 file\n"
  end

  # The plan marks each file that the head says the conformance does not
  # load, and no other.
  def test_a_contract_says_which_files_its_conformance_does_not_load
    body = <<~'RUBY'
          stands_on "parcel_post", { "lib/parcel_post/stamp.rb" => ["def code"] }, part: :stamps, loaded: false
          stands_on "parcel_post", { "lib/parcel_post/seal.rb" => ["def wax"] }
          def self.write(page) = nil
    RUBY
    dir = root("shapes/plain_unloaded" => body)
    unloaded = Contracts.all(dir).first.implementation
    assert_equal ["lib/parcel_post/stamp.rb"], unloaded.unloaded
    rows = %w[stamp seal].to_h { ["lib/parcel_post/#{_1}.rb", { gem: "parcel_post-1.0", sha256: "0" * 64, lines: [1] }] }
    unloaded.define_singleton_method(:evidence) { |files, _lock, _cache| rows.slice(*files.values.flat_map(&:keys)).transform_values(&:dup) }
    plan = unloaded.plan(LOCK, "/cache")
    assert_equal [[:stamps], [false, nil]], [plan.fetch(:parts), plan.fetch(:sources).values_at(*rows.keys).map { _1[:loaded] }]
    index = Contracts::Index.text(Contracts.all(dir))
    assert_includes index, "- Stands on parcel_post: 1 line of 1 file\n"
    assert_includes index, "- Its part `stamps` stands on parcel_post: 1 line of 1 file, which the conformance does not load\n"
  end

  # A text that is a part of its line is looked up that way, and only
  # where the head says so.
  def test_a_contract_says_which_lines_it_looks_up_as_parts
    body = <<~'RUBY'
          stands_on "parcel_post", { "lib/parcel_post/stamp.rb" => ["press(ink,"] }, partial: true
          stands_on "parcel_post", { "lib/parcel_post/seal.rb" => ["wax = 1"] }
          def self.write(page) = nil
    RUBY
    dir = root("shapes/plain_partial" => body)
    partial = Contracts.all(dir).first.implementation
    assert_equal ["lib/parcel_post/stamp.rb"], partial.partial
    assert_empty partial.unloaded
    stamp = "module ParcelPost\n  # press(ink, later)\n  STAMP = press(ink,\n    paper)\nend\n"
    assert_equal [3], LockedFiles.file_evidence("lib/parcel_post/stamp.rb", stamp, ["press(ink,"], "parcel_post-1.2.0", part: true).fetch(:lines)
    assert_nil LockedFiles.file_evidence("lib/parcel_post/stamp.rb", stamp, ["press(ink,"], "parcel_post-1.2.0")
    assert_includes Contracts::Index.text(Contracts.all(dir)), "- Stands on parcel_post: 2 lines of 2 files, each text a part of its line\n"
  end

  # The question is read from the application once for the plan, and the
  # contract holds its conformance to the question of its own run.
  def test_a_contract_asks_its_conformance_about_the_application
    body = <<~'RUBY'
          observed_by "plain_asker_conformance"
          asks("config/parcels.rb") { |text| text.scan(/stamp :(\w+)/).flatten }
          asks("config/absent.rb") { raise "no such file to read" }
          def self.write(page)
            page.add("class ::Asker\nend\n") if page.observed.fetch("stamps") == page.asked.fetch("config/parcels.rb")
          end
    RUBY
    dir = root("shapes/plain_asker" => body)
    File.write(File.join(dir, "shapes/plain_asker/plain_asker_conformance.rb"), "")
    asker = Contracts.all(dir).first.implementation
    Dir.mktmpdir do |app|
      FileUtils.mkdir_p(File.join(app, "config"))
      File.write(File.join(app, "config/parcels.rb"), "stamp :red\nstamp :blue\n")
      plan = asker.plan(LOCK, app, app)
      assert_equal({ "config/parcels.rb" => %w[red blue], "config/absent.rb" => nil }, plan.fetch(:asked))
      assert_match(/got no root/, assert_raises(RuntimeError) { asker.plan(LOCK, app) }.message)
      run = Contracts::Run.new(root: app, files: {}, lock: LOCK, cache: app, folder: app, report: {}, text: "")
      answer = ->(stamps) { File.write(File.join(app, "observations.json"), JSON.generate(plan.merge(asked: { "config/parcels.rb" => stamps, "config/absent.rb" => nil }, seen: { stamps: }))) }
      answer.call(%w[red blue])
      assert_equal "class ::Asker\nend\n", asker.render(run).first
      answer.call(%w[red])
      assert_match(/answered another question than this run's/, assert_raises(RuntimeError) { asker.render(run) }.message)
    end
  end

  def test_a_contract_names_the_facts_it_is_written_for
    body = <<~'RUBY'
          observed_by "plain_namer_conformance"
          def self.write(page)
            page.observed(stamps: %i[red blue], count: 2)
            page.add("class ::Namer\nend\n")
          end
    RUBY
    dir = root("shapes/plain_namer" => body)
    File.write(File.join(dir, "shapes/plain_namer/plain_namer_conformance.rb"), "")
    namer = Contracts.all(dir).first.implementation
    Dir.mktmpdir do |folder|
      run = Contracts::Run.new(files: {}, lock: LOCK, cache: folder, folder:, report: {}, text: "")
      saw = ->(seen) { File.write(File.join(folder, "observations.json"), JSON.generate(namer.plan(LOCK, folder).merge(seen:))) }
      saw.call(stamps: %w[red blue], count: 2, more: true)
      text, report = namer.render(run)
      assert_equal "class ::Namer\nend\n", text
      # What the contract read is in its report, for its certificate.
      assert_equal({ "stamps" => %w[red blue], "count" => 2, "more" => true }, report.fetch(:observations))
      saw.call(stamps: %w[red], count: 3)
      error = assert_raises(RuntimeError) { namer.render(run) }
      assert_match(/the conformance saw another value of stamps, count than the contract is written for/, error.message)
    end
  end

  def test_a_contract_asks_whether_one_before_it_wrote
    body = <<~'RUBY'
          def self.write(page)
            before = page.wrote("stamp_reader") or page.stop("no stamps")
            page.add("class ::Follower\n  STAMPS: #{before.fetch(:stamps)}\nend\n")
          end
    RUBY
    follower = Contracts.all(root("shapes/plain_follower" => body)).first.implementation
    run = ->(earlier) { follower.render(Contracts::Run.new(files: {}, report: { contracts: earlier }, text: "")) }
    assert_equal "class ::Follower\n  STAMPS: 2\nend\n", run.call(stamp_reader: { written: true, stamps: 2 }).first
    assert_equal ["", { unresolved: "no stamps" }], run.call(stamp_reader: { unresolved: "no locked source", stamps: 2 })
    assert_equal ["", { unresolved: "no stamps" }], run.call({})
  end

  def test_a_contract_runs_after_the_one_it_names
    dir = root("shapes/order_last" => idle, "shapes/order_early" => idle("    after \"model_queries\""),
               "shapes/order_b" => idle("    after \"order_early\""), "shapes/order_a" => idle("    after \"order_early\""),
               "shapes/order_c" => idle("    after \"order_a\""))
    order = Contracts.ordered(Contracts.all(dir))
    assert_equal %w[order_early order_a order_b order_c], order.fetch("model_queries").map(&:name)
    assert_equal %w[order_last], order.fetch("with_application").map(&:name)
  end

  # A contract of one gem may name a contract of another gem, which an
  # application without that gem does not get.
  def test_a_contract_keeps_its_place_without_the_one_it_names
    dir = root("gems/parcel_post/post_first" => idle("    after \"model_queries\""),
               "gems/wax_seal/seal_second" => idle("    after \"post_first\""),
               "shapes/shape_third" => idle("    after \"seal_second\""))
    all = Contracts.all(dir)
    chosen = Contracts.for("GEM\n  specs:\n    wax_seal (1.0.0)\n", dir)
    assert_equal %w[seal_second shape_third], chosen.map(&:name)
    assert_match(/seal_second runs after post_first/, assert_raises(Contracts::Refused) { Contracts.ordered(chosen) }.message)
    order = Contracts.ordered(chosen, among: all)
    assert_equal %w[seal_second shape_third], order.fetch("model_queries").map(&:name)
    assert_equal [], order.fetch("with_application")
    without = Contracts.for("GEM\n  specs:\n    rake (13.0.0)\n", dir)
    assert_equal %w[shape_third], Contracts.ordered(without, among: all).fetch("model_queries").map(&:name)
  end

  def test_an_order_that_cannot_be_kept_is_refused
    unknown = root("shapes/lost_place" => idle("    after \"nowhere\""))
    assert_match(/lost_place runs after nowhere/, assert_raises(Contracts::Refused) { Contracts.ordered(Contracts.all(unknown)) }.message)
    circle = root("shapes/circle_a" => idle("    after \"circle_b\""), "shapes/circle_b" => idle("    after \"circle_a\""))
    assert_match(/wait for each other: circle_a, circle_b/, assert_raises(Contracts::Refused) { Contracts.ordered(Contracts.all(circle)) }.message)
    # A stage that moved into a folder took its name with it.
    moved = root("shapes/model_queries" => idle)
    assert_match(/model_queries is a contract and a place/, assert_raises(Contracts::Refused) { Contracts.ordered(Contracts.all(moved)) }.message)
  end

  # A contract can follow a stage that has not moved yet, and the stage's
  # own contract takes that name when it moves.
  def test_a_contract_keeps_its_place_when_the_stage_before_it_moves
    late = "shapes/late_stage"
    before = Contracts.ordered(Contracts.all(root(late => idle("    after \"early_stage\""))), %w[first_place early_stage])
    assert_equal({ "first_place" => [], "early_stage" => %w[late_stage] }, before.transform_values { _1.map(&:name) })
    both = root(late => idle("    after \"early_stage\""), "shapes/early_stage" => idle("    after \"first_place\""))
    after = Contracts.ordered(Contracts.all(both), %w[first_place])
    assert_equal({ "first_place" => %w[early_stage late_stage] }, after.transform_values { _1.map(&:name) })
  end

  def test_each_contract_runs_the_same_way
    dir = root("shapes/run_first" => format(WRITE, "First") + "\n    def self.probe(text, report) = text.lines.size + report.fetch(:seen).size",
               "shapes/run_second" => "    after \"run_first\"\n" + format(WRITE, "Second"),
               "shapes/run_silent" => idle("    after \"run_second\""))
    output = Dir.mktmpdir
    Minitest.after_run { FileUtils.remove_entry(output) }
    report = { summary: {} }
    stages = Contracts::Stages.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report:)
    measures = []
    text, measured = stages.stage("with_application", "class ::Start\nend\n", :before) { |written| (measures << written).size }
    assert_equal "class ::Start\nend\nclass ::First\nend\nclass ::Second\nend\n", text
    # A contract that adds nothing is not measured again.
    assert_equal ["class ::Start\nend\nclass ::First\nend\n", text], measures
    assert_equal 2, measured
    # The counts after each contract that wrote, by its name.
    assert_equal({ run_first: 1, run_second: 2 }, report[:measures])
    assert_equal ["class ::Start\nend\n", :before], stages.stage("model_queries", "class ::Start\nend\n", :before) { flunk }
    refute File.exist?(File.join(output, "contracts/run_first/open"))
    # A place whose signatures a later stage closes says so in each folder.
    Dir.mktmpdir do |opened|
      later = Contracts::Stages.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output: opened, report: { summary: {} })
      later.stage("with_application", "", nil, open: "a later stage declares ::Start") { 0 }
      assert_equal "a later stage declares ::Start\n", File.read(File.join(opened, "contracts/run_silent/open"))
    end
    # Each contract sees the reports of those before it, and leaves its
    # signatures and its report in a folder of its own. The report says
    # whether the contract wrote.
    wrote = { seen: %i[summary contracts measures], written: true }
    assert_equal({ run_first: wrote, run_second: wrote, run_silent: {} }, report[:contracts])
    assert_equal "class ::Start\nend\nclass ::First\nend\n", File.read(File.join(output, "contracts/run_first/signature.rbs"))
    assert_equal({ "seen" => %w[summary contracts measures], "written" => true }, JSON.parse(File.read(File.join(output, "contracts/run_second/report.json"))))
    assert_equal({ run_first: 7, run_second: 0, run_silent: 0 }, stages.probes)
  end

  # The next place gets the counts after the last contract that changed
  # something: a contract that adds nothing after a note, and one the lock
  # leaves out at the end of the place, move no count.
  def test_a_place_hands_on_the_measure_of_its_last_contract_that_changed_something
    note = "    after \"testing\"\n    def self.write(page)\n      page.annotate(\"app/stamp.rb\", 1, \"#: ::Integer\")\n    end"
    dir = root("gems/parcel_post/hand_note" => note,
               "gems/parcel_post/hand_quiet" => idle("    after \"hand_note\""),
               "gems/wax_seal/hand_unlocked" => "    after \"hand_quiet\"\n" + format(WRITE, "Unlocked"))
    chosen = Contracts.for(LOCK, dir)
    assert_equal %w[hand_note hand_quiet], chosen.map(&:name)
    Dir.mktmpdir do |output|
      report = {}
      stages = Contracts::Stages.new(chosen, root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report:, among: Contracts.all(dir))
      counts = 0
      text, measured, checked = stages.stage("testing", "class ::Start\nend\n", :before, checked: { "app/stamp.rb" => "size\n" }) do |_, files|
        { errors: counts += 1, read: files.fetch("app/stamp.rb") }
      end
      first = { errors: 1, read: "size #: ::Integer\n" }
      assert_equal ["class ::Start\nend\n", first, { "app/stamp.rb" => "size #: ::Integer\n" }], [text, measured, checked]
      # Only the contract that changed something has counts by its name.
      assert_equal({ hand_note: first }, report[:measures])
      assert_equal %i[hand_note hand_quiet], report[:contracts].keys
      assert_equal [text, first], stages.stage("model_queries", text, measured) { flunk }
    end
  end

  def test_a_contract_can_change_what_the_stages_before_wrote
    change = "    def self.write(page)\n      page.rewrite { |text| text.sub(\"class ::Start\\n\", \"class ::Start\\n  def size: () -> ::Integer\\n\") }\n%s    end"
    dir = root("shapes/change_only" => format(change, ""),
               "shapes/change_more" => "    after \"change_only\"\n" + format(change.sub("size", "count"), "      page.add(\"class ::More\\nend\\n\")\n"),
               "shapes/change_stop" => "    after \"change_more\"\n" + format(change, "      page.stop(\"nothing to say\")\n"))
    Dir.mktmpdir do |output|
      report = {}
      stages = Contracts::Stages.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report:)
      text, = stages.stage("with_application", "class ::Start\nend\n", nil) { nil }
      assert_equal "class ::Start\n  def count: () -> ::Integer\n  def size: () -> ::Integer\nend\nclass ::More\nend\n", text
      # A place that takes no measure publishes no counts.
      assert_equal({}, report[:measures])
      # A contract that stops keeps nothing of what it changed.
      assert_equal({ change_only: { written: true }, change_more: { written: true }, change_stop: { unresolved: "nothing to say" } }, report[:contracts])
    end
  end

  # A contract can put a note for the checker at the end of a line of a
  # checked file. The contracts after it read the file with the note, and
  # so does the measure.
  def test_a_contract_can_put_a_note_for_the_checker_in_a_checked_file
    note = "    def self.write(page)\n      page.annotate(\"app/stamp.rb\", %d, %s)\n%s    end"
    # A probe that takes three arguments reads the files with the notes
    # as they stood after its contract.
    probe = "\n    def self.probe(_text, report, checked) = [checked.fetch(\"app/stamp.rb\").lines[1], report.fetch(:annotations).size].join.size"
    dir = root("shapes/note_first" => format(note, 2, "\"#: ::Integer\"", "") + probe,
               "shapes/note_reader" => "    after \"note_first\"\n    def self.write(page)\n      page.note(read: page.checked.fetch(\"app/stamp.rb\").lines[1])\n      page.add(\"class ::Reader\\nend\\n\")\n    end",
               "shapes/note_stop" => "    after \"note_reader\"\n" + format(note, 1, "\"# @type var size: ::Integer\"", "      page.stop(\"nothing to say\")\n"),
               "shapes/note_wide" => "    after \"note_stop\"\n" + format(note, 3, "\"#: ::String\"", ""))
    source = "size = count\r\nsize = size.to_i\r\nname"
    Dir.mktmpdir do |output|
      report = {}
      stages = Contracts::Stages.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report:)
      measures = []
      text, measured, checked = stages.stage("with_application", "", :before, checked: { "app/stamp.rb" => source, "app/seal.rb" => "wax\n" }) do |written, copies|
        measures << [written, copies.fetch("app/stamp.rb")]
        measures.size
      end
      noted = "size = count\r\nsize = size.to_i #: ::Integer\r\nname"
      assert_equal ["class ::Reader\nend\n", 3, { "app/stamp.rb" => "#{noted} #: ::String", "app/seal.rb" => "wax\n" }], [text, measured, checked]
      # The source that came in is as it was.
      assert_equal "size = count\r\nsize = size.to_i\r\nname", source
      # A note alone is measured, and a contract that stops keeps none.
      assert_equal [["", noted], ["class ::Reader\nend\n", noted], ["class ::Reader\nend\n", "#{noted} #: ::String"]], measures
      assert_equal({ written: true, annotations: [{ path: "app/stamp.rb", line: 2, note: "#: ::Integer" }] }, report[:contracts][:note_first])
      assert_equal({ read: "size = size.to_i #: ::Integer\r\n", written: true }, report[:contracts][:note_reader])
      assert_equal({ unresolved: "nothing to say" }, report[:contracts][:note_stop])
      assert_equal 1, report[:measures][:note_first]
      # The files after a contract in the middle of the place, by its name.
      assert_equal [noted, noted, "#{noted} #: ::String"], %w[note_first note_stop note_wide].map { stages.checked(_1).fetch("app/stamp.rb") }
      assert_nil stages.checked("note_code")
      assert_equal "size = size.to_i #: ::Integer\r\n1".size, stages.probes.fetch(:note_first)
      # A place that hands on no files gives two values, as before.
      assert_equal ["", nil], Contracts::Stages.new([], root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report: {}).stage("model_queries", "", nil) { nil }
    end
    first = Contracts.all(dir).find { _1.name == "note_first" }.implementation
    run = ->(checked) { first.render(Contracts::Run.new(files: {}, report: {}, text: "", checked:)) }
    assert_match(/hands on no checked files/, assert_raises(RuntimeError) { run.call(nil) }.message)
    assert_match(%r{app/stamp.rb is not a checked file}, assert_raises(ArgumentError) { run.call({}) }.message)
    assert_match(%r{app/stamp.rb has no line 2}, assert_raises(ArgumentError) { run.call("app/stamp.rb" => "one\n") }.message)
    # A line takes a note where nothing follows the column, and one note
    # of a contract: the contract reads the files with its own notes.
    asking = "    def self.write(page)\n      room = -> { [page.takes_note?(\"app/stamp.rb\", 1, after: 4), page.takes_note?(\"app/stamp.rb\", 1, after: 12), page.takes_note?(\"app/stamp.rb\", 2, after: 3)] }\n" \
      "      before = room.call\n      page.annotate(\"app/stamp.rb\", 1, \"#: ::Integer\")\n      page.note(before:, after: room.call, read: page.checked.fetch(\"app/stamp.rb\"))\n    end"
    twice = Contracts.all(root("shapes/note_twice" => asking)).first.implementation
    _, told = twice.render(Contracts::Run.new(files: {}, report: {}, text: "", checked: { "app/stamp.rb" => "size = count  \nname # kept\n" }))
    assert_equal [[false, true, false], [false, false, false], "size = count   #: ::Integer\nname # kept\n"], told.values_at(:before, :after, :read)
    assert_match(%r{app/seal.rb is not a checked file}, assert_raises(ArgumentError) { Contracts::Page.new(first, Contracts::Run.new(checked: {})).takes_note?("app/seal.rb", 1, after: 0) }.message)
    bad = Contracts.all(root("shapes/note_code" => format(note, 1, "\"size = 1\"", ""))).first.implementation
    assert_match(/is one comment, not "size = 1"/, assert_raises(ArgumentError) { bad.render(Contracts::Run.new(files: {}, report: {}, text: "", checked: { "app/stamp.rb" => "one\n" })) }.message)
  end

  # A contract can say what a reader gives once its record is saved. That
  # adds no signature and starts no measure; the pipeline holds what was
  # said, with the contract's name, for the saved world.
  def test_a_contract_can_say_what_a_reader_gives_once_its_record_is_saved
    said = "    def self.write(page)\n      page.when_saved(\"Stamp\", :ink, written: \"(::String | nil)\", gives: \"(::String)\", because: \"stamps.ink is NOT NULL\")\n%s    end"
    dir = root("shapes/saved_first" => format(said, ""),
               "shapes/saved_stop" => "    after \"saved_first\"\n" + format(said, "      page.stop(\"nothing to say\")\n"))
    row = { owner: "::Stamp", reader: "ink", written: "::String | nil", gives: "::String", because: "stamps.ink is NOT NULL" }
    Dir.mktmpdir do |output|
      report = {}
      stages = Contracts::Stages.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report:)
      measures = 0
      assert_equal ["class ::Stamp\nend\n", :before], stages.stage("with_application", "class ::Stamp\nend\n", :before) { measures += 1 }
      assert_equal 0, measures
      assert_equal({ written: true, saved: [row] }, report[:contracts][:saved_first])
      # A contract that stops says nothing.
      assert_equal({ unresolved: "nothing to say" }, report[:contracts][:saved_stop])
      assert_equal [row.merge(contract: "saved_first")], stages.saved_readers
    end
    same = "    def self.write(page)\n      page.when_saved(\"Stamp\", :ink, written: \"::String\", gives: \"(::String)\", because: \"none\")\n    end"
    bad = Contracts.all(root("shapes/saved_same" => same)).first.implementation
    assert_match(/Stamp#ink gives \(::String\) once saved, which is the type it is written with/, assert_raises(ArgumentError) { bad.render(Contracts::Run.new(files: {}, report: {}, text: "")) }.message)
  end

  def test_the_head_and_the_lean_file_hold_what_a_contract_says
    dir = root("shapes/plain_head" => idle("    derives \"the kinds of a stamp\"\n    assumes \"no file opens Stamp again\""))
    head = Contracts.all(dir).first.implementation
    assert_equal [["the kinds of a stamp"], ["no file opens Stamp again"]], [head.derived, head.assumptions]
    lean = Contracts::Lean.new("PlainHead")
    lean.decide "accepts", lean.words(%w[ink wax]), lean.tuple(lean.tag("minute"), 60), about: "kinds"
    lean.state "(3 : Int) ≤ floorOf 3", by: "floor_holds _", about: "the floor"
    assert_equal "import PlainHead\nopen Sigfactory.PlainHead\n/-- kinds -/\n" \
      "theorem emitted_0 : accepts [\"ink\", \"wax\"] (.minute, 60) = true := by decide +kernel\n" \
      "/-- the floor -/\ntheorem emitted_1 : (3 : Int) ≤ floorOf 3 := floor_holds _\n", lean.text
    assert_raises(RuntimeError) { lean.word("a \"quote\"") }
    assert_equal '"(\"a\" | \"b\")?"', lean.string('("a" | "b")?')
    assert_raises(RuntimeError) { lean.string("a\nb") }
    assert_raises(RuntimeError) { lean.tag("Minute now") }
  end

  # A checker that the model of another contract proves can decide on
  # lines of this one.
  def test_a_certificate_can_use_the_model_of_another_contract
    certify = "    def self.certify(lean, report, signatures)\n" \
      "      lean.decide lean.of(\"lent_model\", \"accepts\"), lean.word(report.fetch(\"kind\")), about: \"the kind\"\n    end"
    dir = root("shapes/lent_model" => idle, "shapes/borrower" => idle("    certifies_with \"lent_model\"\n#{certify}"),
               "shapes/borrows_none" => idle("    certifies_with \"nobody\""))
    %w[lent_model borrower].each { File.write(File.join(dir, "shapes/#{_1}/#{_1.split('_').map(&:capitalize).join}.lean"), "") }
    contracts = Contracts.all(dir)
    lent, borrower, lost = %w[lent_model borrower borrows_none].map { |name| contracts.find { _1.name == name } }
    assert_equal [lent.model, borrower.model], Contracts.models(borrower, contracts)
    assert_equal [lent.model], Contracts.models(lent, contracts)
    assert_match(/borrows_none certifies with nobody, which is no contract here with a Lean model/,
      assert_raises(Contracts::Refused) { Contracts.models(lost, contracts) }.message)
    Dir.mktmpdir do |folder|
      File.write(File.join(folder, "report.json"), JSON.generate(written: true, kind: "ink"))
      File.write(File.join(folder, "signature.rbs"), "")
      assert_equal "import Borrower\nimport LentModel\nopen Sigfactory.Borrower\n/-- the kind -/\n" \
        "theorem emitted_0 : Sigfactory.LentModel.accepts \"ink\" = true := by decide +kernel\n", borrower.implementation.certificate(folder)
    end
    assert_match(/does not say `certifies_with "stranger"`/, assert_raises(RuntimeError) { Contracts::Lean.new("Borrower").of("stranger", "accepts") }.message)
    assert_includes Contracts::Index.text(contracts.first(2)), "- Its certificate also uses the model of: `lent_model`\n"
  end

  # A place that the chain does not reach would leave its contracts out.
  # At a place of the model queries a contract writes no line: it puts
  # keys and members on the sheets, and its signatures are the text that
  # the chain wrote from the sheets.
  def test_a_contract_puts_keys_and_members_on_the_sheets_of_the_models
    put = "    def self.write(page)\n      page.models.each do |sheet|\n        sheet.key(\"label\", write: \"::String\", pluck: \"::String?\")\n        sheet.member(:aliases, \"  def label: () -> ::String?\\n\", on: %i[model])\n      end\n      page.note(models: page.models.map(&:name))\n    end"
    dir = root("shapes/sheet_key" => "    after \"model_keys\"\n#{put}",
               "shapes/sheet_reader" => "    after \"sheet_key\"\n    def self.write(page) = page.note(keys: page.models.flat_map { _1.write.keys })")
    sheet = PortableModelSheet.new("Parcel", {}, Prism.parse("class Parcel\nend\n").value.statements.body.first)
    Dir.mktmpdir do |output|
      report = {}
      stages = Contracts::Stages.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report:)
      before = "class ::Start\nend\n"
      text, = stages.stage("model_keys", before, nil, models: [sheet]) { flunk }
      assert_equal before, text
      assert_equal [{ "label" => "::String" }, {}, { "label" => "::String?" }, "  def label: () -> ::String?\n"], [sheet.write, sheet.where, sheet.pluck, sheet.members(:model)]
      # What a contract put on a sheet counts as written, and what one
      # read there does not.
      assert_equal({ sheet_key: { models: ["Parcel"], written: true }, sheet_reader: { keys: ["label"] } }, report[:contracts])
      # Until the chain says what it wrote from the sheets, the examples
      # and the certificates would read signatures without the members.
      assert_match(/did not say what it wrote from the sheets of the models, which sheet_key, sheet_reader/, assert_raises(Contracts::Refused) { stages.probes }.message)
      whole = "#{before}class ::Parcel\n#{sheet.members(:model)}end\n"
      stages.sheets_written(whole)
      assert_equal [whole, whole], [stages.signatures("sheet_key"), File.read(File.join(output, "contracts/sheet_key/signature.rbs"))]
      stages.probes
      assert_raises(RBS::ParsingError) { stages.sheets_written("class ::Open\n") }
    end
    key = Contracts.all(dir).find { _1.name == "sheet_key" }.implementation
    assert_match(/hands on no models/, assert_raises(RuntimeError) { key.render(Contracts::Run.new(files: {}, report: {}, text: "")) }.message)
    # A sheet cannot give back what stands on it, so a contract that
    # stops after it put something there is an error.
    late = Contracts.all(root("shapes/sheet_stop" => put.sub("      page.note", "      page.stop(\"nothing to say\")\n      page.note"))).first.implementation
    fresh = PortableModelSheet.new("Parcel", {}, Prism.parse("class Parcel\nend\n").value.statements.body.first)
    assert_match(/SheetStop stopped \(nothing to say\) after it said something of a model/,
      assert_raises(RuntimeError) { late.render(Contracts::Run.new(files: {}, report: {}, text: "", models: [fresh])) }.message)
    early = Contracts.all(root("shapes/sheet_wait" => "    def self.write(page)\n      page.models\n      page.stop(\"nothing to say\")\n    end")).first.implementation
    assert_equal ["", { unresolved: "nothing to say" }], early.render(Contracts::Run.new(files: {}, report: {}, text: "", models: [fresh]))
  end

  # Before the schema render no reader of a model is written. A contract
  # there says what a reader gives that the scan left, and its signatures
  # are the text that the chain renders after the last such place.
  def test_a_contract_types_a_reader_before_the_schema_render
    typed = "    def self.write(page)\n      page.models.each do |model|\n        model.columns.select { _1.left == \"unsupported storage\" }.each { _1.gives(\"::String?\", codec: :plain) }\n      end\n      page.add(\"class ::Plain\\nend\\n\")\n    end"
    dir = root("shapes/plain_columns" => "    after \"scanned\"\n#{typed}",
               "shapes/plain_reader" => "    after \"plain_columns\"\n    def self.write(page) = page.note(typed: page.models.flat_map { |model| model.columns.select(&:type).map(&:to_s) })")
    files = { "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n", "app/models/parcel.rb" => "class Parcel < ApplicationRecord\nend\n" }
    schema = "ActiveRecord::Schema[8.0].define(version: 1) do\n  create_table \"parcels\", force: :cascade do |t|\n    t.json \"label\"\n  end\nend\n"
    scan = Schema.scan(files, schema)
    models = PortableScannedModel.all(scan.fetch(:models), files, schema)
    Dir.mktmpdir do |output|
      report = {}
      stages = Contracts::Stages.new(Contracts.all(dir), root: "/app", files:, lock: LOCK, cache: "/cache", output:, report:)
      declared, = stages.stage("scanned", "", nil, models:) { nil }
      assert_equal "class ::Plain\nend\n", declared
      assert_equal({ plain_columns: { written: true }, plain_reader: { typed: %w[Parcel#id Parcel#label] } }, report[:contracts])
      assert_equal ["::String?", nil, :plain], scan.fetch(:models).first.fetch(:columns).last.values_at(:type, :reason, :codec)
      assert_match(/did not say what it wrote from the sheets of the models, which plain_columns, plain_reader/, assert_raises(Contracts::Refused) { stages.probes }.message)
      whole = Pipeline::Models.render(scan) + declared
      assert_includes whole, "class ::Parcel < ::ApplicationRecord\n  def id: () -> ::Integer?\n  def label: () -> ::String?\nend\n"
      stages.sheets_written(whole)
      assert_equal whole, File.read(File.join(output, "contracts/plain_columns/signature.rbs"))
      stages.probes
    end
    # A contract that types a reader and then stops would leave the type behind.
    late = Contracts.all(root("shapes/plain_stop" => typed.sub("      page.add", "      page.stop(\"nothing to say\")\n      page.add"))).first.implementation
    fresh = PortableScannedModel.all(Schema.scan(files, schema).fetch(:models), files, schema)
    assert_match(/PlainStop stopped \(nothing to say\) after it said something of a model/,
      assert_raises(RuntimeError) { late.render(Contracts::Run.new(files:, report: {}, text: "", models: fresh)) }.message)
  end

  def test_a_place_that_never_ran_stops_the_run
    dir = root("shapes/left_out" => idle("    after \"model_queries\""))
    Dir.mktmpdir do |output|
      stages = Contracts::Stages.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report: {})
      stages.stage("with_application", "", nil) { nil }
      assert_match(/ran no contract at model_queries: left_out/, assert_raises(Contracts::Refused) { stages.probes }.message)
    end
  end

  def test_signatures_that_do_not_parse_stop_the_run
    dir = root("shapes/broken_writer" => "    def self.write(page) = page.add(\"class ::Open\\n\")")
    Dir.mktmpdir do |output|
      stages = Contracts::Stages.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report: {})
      assert_raises(RBS::ParsingError) { stages.stage("with_application", "", nil) { flunk } }
    end
  end

  # The folders of this repository: every one loads, and the order holds.
  def test_the_index_is_what_the_heads_say
    held = File.read(File.join(Contracts::ROOT, "INDEX.md"))
    assert_equal Contracts::Index.text, held,
      "INDEX.md is behind the contracts: run `ruby verification/contracts/list.rb --index > verification/contracts/INDEX.md`"
  end

  def test_the_index_lists_a_contract_from_its_head
    body = <<~'RUBY'
          after "model_queries"
          stands_on "parcel_post", { "lib/parcel_post.rb" => ["def stamp", "ink"], "lib/parcel_post/ink.rb" => ["def dry"] }
          observed_by "stamp_index_conformance", on: :archives
          asks("config/parcels.rb") { |text| text }
          assumes "ink dries before the next stamp"
          def self.write(page) = nil
    RUBY
    dir = root("gems/parcel_post/stamp_index" => body, "shapes/plain_index" => idle)
    File.write(File.join(dir, "gems/parcel_post/stamp_index/stamp_index_conformance.rb"), "")
    File.write(File.join(dir, "gems/parcel_post/stamp_index/StampIndex.lean"), "")
    page = Contracts::Index.text(Contracts.all(dir))
    assert_includes page, <<~MARKDOWN
      ## After the stage `model_queries`

      ### stamp_index

      A made-up contract.

      - Folder: [gems/parcel_post/stamp_index](gems/parcel_post/stamp_index/)
      - Reads the signatures after: `model_queries`
      - Stands on parcel_post: 3 lines of 2 files
      - Conformance: runs on gems installed from the locked archives
      - Asks the application: `config/parcels.rb`
      - Takes for true: ink dries before the next stamp
      - Lean model: [StampIndex.lean](gems/parcel_post/stamp_index/StampIndex.lean)
    MARKDOWN
    assert_includes page, "- Folder: [shapes/plain_index](shapes/plain_index/), a rule about the shape of any application's code\n"
    assert_includes page, "- Conformance: none\n- Lean model: none\n"
  end

  def test_the_contracts_here_can_be_ordered
    contracts = Contracts.all
    refute_empty contracts
    assert_equal contracts.size, Contracts.ordered(contracts).values.sum(&:size)
    contracts.each { assert_respond_to _1.implementation, :render }
    # Each model that a certificate is to use is one that is here.
    contracts.each { Contracts.models(_1, contracts) }
  end

  def test_written_finds_a_class_inside_a_module_by_its_full_name
    written = Contracts::Written.new(<<~RBS)
      module ::ParcelPost
        class Stamp
          def code: () -> ::String
        end
      end
      class ::ParcelPost::Stamp
        def ink: () -> ::Symbol
      end
    RBS
    assert_equal %i[code ink], written.members("ParcelPost::Stamp").map(&:name)
    assert_equal 1, written.methods("::ParcelPost::Stamp", :code).size
    assert_empty written.members("Stamp")
  end

  def test_written_answers_for_one_method_as_rbs_prints_it
    written = Contracts::Written.new(<<~RBS)
      class ::Stamp
        def code: () -> ::String
        def self.code: (::Integer) -> ::Stamp
        def ink: () -> ::Symbol
               | (::String) -> ::Symbol?
      end
      class ::Stamp
        def press: () -> void
        def press: (::Integer) -> void
      end
    RBS
    assert_equal ["() -> ::String", "(::Integer) -> ::Stamp"], written.overloads("Stamp", :code)
    assert_equal ["(::Integer) -> ::Stamp"], written.overloads("Stamp", "code", kind: :singleton)
    assert_equal "::String", written.returns("Stamp", :code, kind: :instance)
    # One answer or none: a second declaration, of any kind, and a second overload give nil.
    assert_nil written.returns("Stamp", :code)
    assert_nil written.returns("Stamp", :ink)
    assert_nil written.returns("Stamp", :press)
    assert_nil written.returns("Stamp", :missing)
  end

  def test_a_lean_tag_is_the_name_as_lean_writes_it
    lean = Contracts::Lean.new("Stamp")
    assert_equal ".readOnly", lean.tag("read_only")
    assert_equal "[.minute, .filledArray]", lean.tags(%w[minute filled_array])
    assert_raises(RuntimeError) { lean.tag("Read only") }
  end
end

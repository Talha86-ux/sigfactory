# frozen_string_literal: true

# Holds the layout to its promises on made-up folders: a contract is found
# by its folder alone, a gem's contract is left out when the lock lacks the
# gem, the order follows what each contract names, and each runs the same
# way. The last test loads the real folders.

require "minitest/autorun"
require "tmpdir"
require_relative "contracts"

class ContractsTest < Minitest::Test
  LOCK = "GEM\n  remote: https://rubygems.org/\n  specs:\n    parcel_post (1.2.0)\n      rack (>= 2)\n    rack (3.0.0)\n"

  # A root with one contract a path, such as "gems/parcel_post/stamp_reader"
  # or "shapes/plain_reader", each with the body its module gets.
  def root(contracts)
    dir = Dir.mktmpdir
    Minitest.after_run { FileUtils.remove_entry(dir) }
    contracts.each do |path, body|
      name = File.basename(path)
      FileUtils.mkdir_p(File.join(dir, path))
      constant = name.split("_").map(&:capitalize).join
      File.write(File.join(dir, path, "#{name}.rb"), "module Contracts\n  module #{constant}\n#{body}\n  end\nend\n")
    end
    dir
  end

  RENDER = "    def self.render(run) = [run.text + \"class ::%s\\nend\\n\", { seen: run.report.keys }]"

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

  def test_a_contract_runs_after_the_one_it_names
    dir = root("shapes/order_last" => "", "shapes/order_early" => "    AFTER = \"formatted\"",
               "shapes/order_b" => "    AFTER = \"order_early\"", "shapes/order_a" => "    AFTER = \"order_early\"",
               "shapes/order_c" => "    AFTER = \"order_a\"")
    order = Contracts.ordered(Contracts.all(dir))
    assert_equal %w[order_early order_a order_b order_c], order.fetch("formatted").map(&:name)
    assert_equal %w[order_last], order.fetch("with_application").map(&:name)
  end

  def test_an_order_that_cannot_be_kept_is_refused
    unknown = root("shapes/lost_place" => "    AFTER = \"nowhere\"")
    assert_match(/lost_place runs after nowhere/, assert_raises(Contracts::Refused) { Contracts.ordered(Contracts.all(unknown)) }.message)
    circle = root("shapes/circle_a" => "    AFTER = \"circle_b\"", "shapes/circle_b" => "    AFTER = \"circle_a\"")
    assert_match(/wait for each other: circle_a, circle_b/, assert_raises(Contracts::Refused) { Contracts.ordered(Contracts.all(circle)) }.message)
  end

  def test_each_contract_runs_the_same_way
    dir = root("shapes/run_first" => format(RENDER, "First") + "\n    def self.probe(text, report) = text.lines.size + report.fetch(:seen).size",
               "shapes/run_second" => "    AFTER = \"run_first\"\n" + format(RENDER, "Second"),
               "shapes/run_silent" => "    AFTER = \"run_second\"\n    def self.render(run) = [run.text, {}]")
    output = Dir.mktmpdir
    Minitest.after_run { FileUtils.remove_entry(output) }
    report = { summary: {} }
    pipeline = Contracts::Pipeline.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report:)
    measures = []
    text, measured = pipeline.stage("with_application", "class ::Start\nend\n", :before) { |written| (measures << written).size }
    assert_equal "class ::Start\nend\nclass ::First\nend\nclass ::Second\nend\n", text
    # A contract that adds nothing is not measured again.
    assert_equal ["class ::Start\nend\nclass ::First\nend\n", text], measures
    assert_equal 2, measured
    assert_equal ["class ::Start\nend\n", :before], pipeline.stage("formatted", "class ::Start\nend\n", :before) { flunk }
    # Each contract sees the reports of those before it, and leaves its
    # signatures and its report in a folder of its own.
    assert_equal({ run_first: { seen: %i[summary contracts] }, run_second: { seen: %i[summary contracts] }, run_silent: {} }, report[:contracts])
    assert_equal "class ::Start\nend\nclass ::First\nend\n", File.read(File.join(output, "contracts/run_first/signature.rbs"))
    assert_equal({ "seen" => %w[summary contracts] }, JSON.parse(File.read(File.join(output, "contracts/run_second/report.json"))))
    assert_equal({ run_first: 6, run_second: 0, run_silent: 0 }, pipeline.probes)
  end

  def test_signatures_that_do_not_parse_stop_the_run
    dir = root("shapes/broken_writer" => "    def self.render(run) = [run.text + \"class ::Open\\n\", {}]")
    Dir.mktmpdir do |output|
      pipeline = Contracts::Pipeline.new(Contracts.all(dir), root: "/app", files: {}, lock: LOCK, cache: "/cache", output:, report: {})
      assert_raises(RBS::ParsingError) { pipeline.stage("with_application", "", nil) { flunk } }
    end
  end

  # The folders of this repository: every one loads, and the order holds.
  def test_the_contracts_here_can_be_ordered
    contracts = Contracts.all
    refute_empty contracts
    assert_equal contracts.size, Contracts.ordered(contracts).values.sum(&:size)
    contracts.each { assert_respond_to _1.implementation, :render }
  end
end

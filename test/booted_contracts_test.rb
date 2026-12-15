# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "sigfactory/bodies"
require "sigfactory/contracts"

# The booted shop answers for the methods of its gems that a contract
# stands on, and the contract stands or not by those answers. The
# contracts here are invented; the methods are Rails's own.
class BootedContractsTest < Minitest::Test
  C = Sigfactory::Contracts

  RELATION = "lib/active_record/relation.rb"

  # What an app or a gem can do to a library's method after the library
  # defined it.
  LOUD = <<~RUBY
    module LoudRelation
      def load(&block) = super
    end

    ActiveSupport.on_load(:active_record) do
      ActiveRecord::Relation.prepend(LoudRelation)
      ActiveRecord::Relation.class_eval { def blank? = records.blank? }
    end
  RUBY

  def premise(gem, path, key, bodies = ["0" * 64]) = C::Premise.new(gem: gem, path: path, key: key, bodies: bodies)

  def contract(name, *premises) = C::Contract.new(name: name, premises: premises, typed: [])

  # A file of a gem of the shop's bundle, which is not this process's.
  def shop_file(dir, gem, path)
    out, status = Open3.capture2e(Shop::UNBUNDLED, RbConfig.ruby, "-rbundler/setup", "-e", "print Gem.loaded_specs.fetch(ARGV[0]).full_gem_path", gem,
                                  chdir: dir, unsetenv_others: true)
    flunk(out) unless status.success?
    File.join(out, path)
  end

  def test_the_booted_shop_answers_and_the_contracts_stand_by_its_answers
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "config/initializers/loud.rb", LOUD)
      workspace = Sigfactory::Workspace.new(dir)
      declared = Sigfactory::Declarations.read(dir, [])
      save = premise("activerecord", "lib/active_record/persistence.rb", "ActiveRecord::Persistence#save@0")
      version = premise("activesupport", "lib/active_support/gem_version.rb", "ActiveSupport.gem_version@0")
      asked = [contract("saves", save, version),
               contract("loads", premise("activerecord", RELATION, "ActiveRecord::Relation#load@0"), premise("activerecord", RELATION, "ActiveRecord::Relation#blank?@0")),
               contract("folds", premise("paper", "lib/paper.rb", "Paper#fold@0"), premise("activerecord", RELATION, "ActiveRecord::Relation#fold@0"))]

      facts = workspace.fresh_facts(declared, libraries: false, contracts: asked)
      bodies = facts.bodies or flunk("the facts hold no bodies")
      assert_equal [["ActiveRecord::Persistence#save@0", "active", nil],
                    ["ActiveRecord::Relation#blank?@0", "displaced", "defined again in config/initializers/loud.rb"],
                    ["ActiveRecord::Relation#fold@0", "missing", "the file has no such def"],
                    ["ActiveRecord::Relation#load@0", "displaced", "LoudRelation is prepended and answers first"],
                    ["ActiveSupport.gem_version@0", "active", nil],
                    ["Paper#fold@0", "missing", "the bundle has no such gem"]], bodies.map { [_1.key, _1.state, _1.detail] }.sort
      assert_equal [Shop.facts.rails, nil], [bodies.find { _1.key == save.key }.version, bodies.find { _1.gem == "paper" }.version]

      # The app read the file with its own Prism; sigfactory reads the
      # same body from it.
      by_key = bodies.to_h { [_1.key, _1.digest] }
      [save, version].each do |each|
        here = Sigfactory::Bodies.of(File.read(shop_file(dir, each.gem, each.path))).find { _1.key == each.key }.digest
        assert_equal here, by_key.fetch(each.key)
      end

      saves, loads, folds = C.standing(asked, bodies)
      assert_equal [["changed", by_key.fetch(save.key)], ["changed", by_key.fetch(version.key)]], saves.broken.map { [_1.state, _1.detail] }
      assert_equal %w[displaced displaced], loads.broken.map(&:state)
      assert_equal %w[missing missing], folds.broken.map(&:state)

      # With the bodies the app holds on the record, the contract stands,
      # and facts that answer every method asked are not read again.
      FileUtils.rm(File.join(dir, "bin/rails"))
      checked = contract("saves", save.with(bodies: [by_key.fetch(save.key)]), version.with(bodies: ["1" * 64, by_key.fetch(version.key)]))
      kept = workspace.fresh_facts(declared, libraries: false, contracts: [checked])
      assert_equal bodies, kept.bodies
      assert C.standing([checked], kept.bodies).first.stands?
      assert_raises(Sigfactory::Workspace::BootFailed) do
        workspace.fresh_facts(declared, libraries: false, contracts: [contract("cuts", premise("activerecord", RELATION, "ActiveRecord::Relation#to_ary@0"))])
      end
    end
  end

  # An app no contract speaks of is asked about no method, and its facts
  # hold none.
  def test_with_no_contract_the_facts_hold_no_bodies
    assert_nil Shop.facts.bodies
    assert_equal Sigfactory::Facts::FORMAT, JSON.parse(File.read(File.join(Shop::DIR, Sigfactory::Workspace::FACTS))).fetch("sigfactory")
  end
end

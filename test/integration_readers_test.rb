# frozen_string_literal: true

# A runner needs both a forwarding path and a public target for each name.
# Use the shop's live evidence with a test class of our own, which gets
# the names from the runner it includes, as a request spec group does.
require "test_helper"
require "sigfactory/contracts"
require "hegel"

class IntegrationReadersTest < Minitest::Test
  include Hegel::Syntax::Methods

  RUNNER = "ActionDispatch::Integration::Runner"

  def test_only_the_checked_code_brings_in_the_test_class
    Dir.mktmpdir do |dir|
      shop = Sigfactory::Workspace.new(dir)
      names = lambda do |files|
        shop.unknown_references(files, Shop.declarations).map { _1.path.delete_prefix("::") }
      end
      refute_includes names.call([]), "ActionDispatch::IntegrationTest"
      refute_includes names.call([]), RUNNER
      File.write(File.join(dir, "parcel_test.rb"), "class ParcelTest < ActionDispatch::IntegrationTest\nend\n")
      assert_includes names.call(["parcel_test.rb"]), "ActionDispatch::IntegrationTest"
    end
  end

  def facts
    shop = Shop.facts
    base = shop.outside.find { _1.namespace.name == "ActiveSupport::TestCase" }
    runner = base.namespace.with(name: RUNNER, kind: "module", superclass: nil, includes: [], extends: [], constants: [], defined_methods: [])
    test = base.namespace.with(name: "ActionDispatch::IntegrationTest", superclass: "ActiveSupport::TestCase", includes: [RUNNER], defined_methods: [])
    shop.with(outside: shop.outside + [base.with(namespace: runner), base.with(namespace: test)])
  end

  def declarations(data, pattern = /def (request|response):/)
    contracts = Sigfactory::Contracts.shipped.select { _1.name.start_with?("actionpack/integration_readers:") }
    outlines = Shop.outlines + Sigfactory::Outline.of("class ParcelTest < ActionDispatch::IntegrationTest\nend\n")
    files = Sigfactory::Signatures.of(data, Shop.declarations, outlines, contracts)
    files.fetch("action_dispatch/integration/runner.rbs").lines.grep(pattern).map(&:strip).sort
  end

  def test_each_name_needs_its_own_live_reader
    # Only the two test classes take part in forwarding. Keep the full shop's
    # declarations for the integration checks outside this property.
    shop = facts
    data = shop.with(models: [], namespaces: [], outside: shop.outside.select { ["ActiveSupport::TestCase", RUNNER, "ActionDispatch::IntegrationTest"].include?(_1.namespace.name) })
    names = %w[request response]
    assert_equal names.map { "def #{_1}: () -> untyped" }, declarations(data)
    Hegel.test(test_cases: 20, seed: 9) do |tc|
      missing = tc.draw(sampled_from(names))
      wrong = tc.draw(sampled_from([nil, "@other", "@parcel"]))
      readers = data.typed_methods.map do |entry|
        entry.owner == "ActionDispatch::Integration::Session" && entry.name == missing ? entry.with(reads: wrong) : entry
      end
      assert_equal ["def #{(names - [missing]).first}: () -> untyped"], declarations(data.with(typed_methods: readers))
    end
  end

  def test_forwarding_needs_the_same_public_parameters
    shop = facts
    data = shop.with(models: [], namespaces: [], outside: shop.outside.select { ["ActiveSupport::TestCase", RUNNER, "ActionDispatch::IntegrationTest"].include?(_1.namespace.name) })
    pattern = /def (flash|session|process):/
    names = %w[flash process session]
    expected = declarations(data, pattern)
    assert_equal names, expected.map { _1[/def (\w+):/, 1] }
    extra = %w[query body].map { Sigfactory::Facts::Parameter.new(kind: "key", name: _1) }
    extended = data.typed_methods.map do |entry|
      next entry unless entry.owner == "ActionDispatch::Integration::Session" && entry.name == "process"

      entry.with(parameters: entry.parameters + extra)
    end
    assert_match(/\?query: untyped, \?body: untyped\) -> untyped$/, declarations(data.with(typed_methods: extended), /def process:/).first)
    Hegel.test(test_cases: 20, seed: 12) do |tc|
      missing = tc.draw(sampled_from(names))
      other = data.typed_methods.find { _1.owner == "ActionDispatch::Integration::Session" && _1.name == (missing == "process" ? "flash" : "process") }
      changed = data.typed_methods.map do |entry|
        next entry unless entry.owner == other.owner && entry.name == missing

        tc.draw(sampled_from([true, false])) ? entry.with(state: "absent") : entry.with(parameters: other.parameters)
      end
      assert_equal expected.reject { _1.start_with?("def #{missing}:") }, declarations(data.with(typed_methods: changed), pattern)
    end
    assert_empty declarations(data.with(bodies: nil), pattern)
  end

  def test_only_a_public_method_can_receive_the_forwarded_call
    require "sigfactory/definitions"
    base = Class.new { def parcel = nil }
    child = Class.new(base)
    assert_equal base, Sigfactory::Definitions.public_target(child, :parcel).owner
    child.send(:private, :parcel)
    assert_nil Sigfactory::Definitions.public_target(child, :parcel)
    child.send(:protected, :parcel)
    assert_nil Sigfactory::Definitions.public_target(child, :parcel)
  end

  def test_no_path_or_reader_evidence_gives_no_name
    data = facts
    assert_empty declarations(data.with(typed_methods: nil))
    methods = data.bodies.select { _1.key.start_with?("ActionDispatch::Integration::Runner#") }
    assert_equal 4, methods.size
    methods.each { |body| assert_empty declarations(data.with(bodies: data.bodies - [body])) }
  end
end

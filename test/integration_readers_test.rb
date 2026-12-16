# frozen_string_literal: true

# A runner needs both a forwarding path and a reader for each name.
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

  def declarations(data)
    contracts = Sigfactory::Contracts.shipped.select { _1.name.start_with?("actionpack/integration_readers:") }
    outlines = Shop.outlines + Sigfactory::Outline.of("class ParcelTest < ActionDispatch::IntegrationTest\nend\n")
    files = Sigfactory::Signatures.of(data, Shop.declarations, outlines, contracts)
    files.fetch("action_dispatch/integration/runner.rbs").lines.grep(/def (request|response):/).map(&:strip).sort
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

  def test_no_path_or_reader_evidence_gives_no_name
    data = facts
    assert_empty declarations(data.with(typed_methods: nil))
    methods = data.bodies.select { _1.key.start_with?("ActionDispatch::Integration::Runner#") }
    assert_equal 4, methods.size
    methods.each { |body| assert_empty declarations(data.with(bodies: data.bodies - [body])) }
  end
end

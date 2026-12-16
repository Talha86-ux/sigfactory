# frozen_string_literal: true

# The child can supply a type only for the module a test helper brought
# in. Use the shop's missing library as the boot side of the boundary.
require "test_helper"
require "hegel"
require "sigfactory/contracts"

class TestPatchMethodsTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_a_proxy_needs_the_childs_method_and_body_and_an_untouched_variable
    facts = Shop.facts
    contract = Sigfactory::Contracts.shipped.find { _1.name.start_with?("mocha/any_instance:") }
    member = contract.typed.fetch(0)
    body = facts.bodies.find { _1.gem == "mocha" }.with(state: "active", digest: contract.premises.first.bodies.first, detail: nil)
    method = facts.typed_methods.find { _1.owner == member.owner }.with(state: "defined", gem: member.gem, path: member.path, defined_as: "def")
    base = facts.outside.find { _1.namespace.name == "ActiveSupport::TestCase" }
    call = Sigfactory::Facts::Method.new(name: method.name, singleton: false, visibility: "public", parameters: [])
    rows = ["Mocha", member.owner, "#{member.owner}::AnyInstance"].map do |name|
      ns = base.namespace.with(name: name, kind: name.end_with?("AnyInstance") ? "class" : "module", superclass: nil,
                               includes: [], extends: [], constants: [], defined_methods: name == member.owner ? [call] : [])
      base.with(namespace: ns, library: "mocha")
    end
    lib = facts.test_libraries.first.with(feature: "mocking", gem: "mocha", skipped: nil, named: rows)
    data = facts.with(models: [], namespaces: [], outside: [], check_tests: true)
    results = {}
    Hegel.test(test_cases: 32, seed: 45) do |tc|
      state = tc.draw(sampled_from(%w[held replaced missing written disabled]))
      text = results[state] ||= begin
        evidence = lib.with(patch_methods: state == "missing" ? [] : [method],
                            patch_bodies: [state == "replaced" ? body.with(digest: "0" * 64) : body])
        changed = data.with(test_libraries: [evidence], check_tests: state != "disabled")
        written = state == "written" ? { "@any_instance" => "test/parcel_test.rb" } : {}
        Sigfactory::Signatures.of(changed, Shop.declarations, [], [contract], written: written).fetch(Sigfactory::Signatures.path_of(member.owner))
      end
      assert_equal state == "held", text.include?("def any_instance: () -> ::Mocha::ClassMethods::AnyInstance"), text
    end
  end
end

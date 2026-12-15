# frozen_string_literal: true

require "minitest/autorun"
require_relative "readers"
require_relative "../pipeline/chain"

class LocalReturnsTest < Minitest::Test
  def evidence(body)
    Readers.find(Prism.parse("class ParcelCopy; #{body}; end").value)[["ParcelCopy", true, "copy"]]
  end

  def test_aliasing_and_rebinding
    early = evidence("def self.copy(a, b); cargo = a; a = b; cargo; end")
    later = evidence("def self.copy(a, b); cargo = a; cargo = b; return cargo; end")
    assert_equal 0, early[:projection]
    assert_equal 1, later[:projection]
    assert_equal({ target: "cargo", source: { local: "b" }, line: 1 }, later[:flow][:writes].last)
    assert_equal "::String", evidence('def self.copy; result = :parcel; result = "parcel"; result; end')[:type]
    assert_nil evidence("def self.copy(a); a = call(a); a; end")
    assert_nil evidence("def self.copy(a); a = :new if a; a; end")
  end

  def test_same_object_reaches_the_declared_result
    body = "def self.copy(a, b); cargo = a; a = b; cargo; end"
    scope = Module.new
    scope.module_eval("class ParcelCopy; #{body}; end")
    a = Object.new
    b = Object.new
    assert_same a, scope.const_get(:ParcelCopy).copy(a, b)
    signature = Readers.signature({ owner: "ParcelCopy", kind: "class", singleton: true, name: "copy", evidence: evidence(body) })
    code = "class Probe\n def read = ParcelCopy.copy(1, 'remote')\n def wrong = ParcelCopy.copy(1, 'remote')\nend"
    sig = "class Probe\n def read: () -> Integer\n def wrong: () -> String\nend"
    errors = Pipeline::Chain.measure({ "app/probe.rb" => code }, signature + sig)[:diagnostics]
    assert_equal [[3, "Ruby::MethodBodyTypeMismatch"]], errors.map { _1.values_at(:line, :id) }
  end
end

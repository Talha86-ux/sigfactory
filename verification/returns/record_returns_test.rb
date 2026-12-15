# frozen_string_literal: true

require "minitest/autorun"
require_relative "readers"
require_relative "dependency_record_certificates"
require_relative "../pipeline/chain"

class RecordReturnsTest < Minitest::Test
  def evidence(body)
    Readers.find(Prism.parse("class LabelData; #{body}; end").value)[["LabelData", true, "data"]]
  end

  def test_symbol_keys_and_shorthand
    fact = evidence("def self.data(id, text); return { ready: true, id:, label: text }; end")
    assert_equal "{ id: A0, label: A1, ready: true }", fact[:type]
    assert_equal [0, 1, nil], fact[:record].values.map { _1[:slot] }
    assert_nil evidence('def self.data(id); { "id" => id }; end')
    assert_nil evidence("def self.data(id); { id: id, id: nil }; end")
    assert_nil evidence("def self.data(id); { **id }; end")
    assert_nil evidence("def self.data(id); { id: id.to_s }; end")
  end

  def test_duplicate_key_replaces_the_first_value_in_ruby
    scope = Module.new
    scope.module_eval("class LabelData; def self.data(id); { id: id, id: nil }; end; end")
    assert_equal({ id: nil }, scope.const_get(:LabelData).data(Object.new))
  end

  def test_record_fields_stay_linked_to_their_arguments
    body = "def self.data(id) = { id:, ready: true }"
    fact = evidence(body)
    signature = Readers.signature({ owner: "LabelData", kind: "class", singleton: true, name: "data", evidence: fact })
    fn = RBS::Parser.parse_signature(signature).last.first.members.first.overloads.first.method_type
    assert_equal [1, { "id" => { "slot" => 0 }, "ready" => { "type" => "true" } }],
                 DependencyRecordCertificates.extract(fn)
    source = "class Probe\n def good = LabelData.data(42)[:id]\n def wrong = LabelData.data(42)[:ready]\nend"
    types = "class Probe\n def good: () -> Integer\n def wrong: () -> Integer\nend"
    result = Pipeline::Chain.measure({ "app/probe.rb" => source }, signature + types)[:diagnostics]
    assert_equal [[3, "Ruby::MethodBodyTypeMismatch"]], result.map { _1.values_at(:line, :id) }
  end
end

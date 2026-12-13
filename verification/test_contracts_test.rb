# frozen_string_literal: true

# Check that method lookup and certificate generation fail closed.
require "minitest/autorun"
require_relative "test_contracts"
require_relative "test_certificates"

class TestContractsTest < Minitest::Test
  def test_requires_consistent_line_digest_and_owner
    source = "module Helper\n  def setup(&block) = block.call\nend\n"
    row = { "name" => "setup", "path" => "helper.rb", "line" => 2, "owner" => "Helper",
            "parameters" => [["block", "block"]], "singleton" => false, "digest" => Digest::SHA256.hexdigest(source) }
    gem = { "name" => "sample", "methods" => [row] }
    assert_equal "inventory", TestContracts.lookup(row, gem, source)
    assert_raises(RuntimeError) { TestContracts.lookup(row, gem, source + "\n") }
    assert_raises(RuntimeError) { TestContracts.lookup(row.merge("line" => 1), gem, source) }
    assert_raises(RuntimeError) { TestContracts.lookup(row.merge("owner" => "Other"), gem, source) }
    assert_raises(RuntimeError) { TestContracts.lookup(row, { "name" => "sample", "methods" => [] }, source) }
  end

  def test_only_observed_boolean_inputs_reach_lean
    row = { "args" => ["assert_empty", []], "success" => true, "assertions" => 2,
            "inputs" => { "responds" => true, "empty" => true } }
    assert_includes TestCertificates.proof(row, 0), "run (.empty true true) = ⟨some true, 2⟩"
    assert_raises(RuntimeError) { TestCertificates.proof(row.merge("success" => "true"), 0) }
    assert_raises(RuntimeError) { TestCertificates.proof(row.merge("assertions" => "2"), 0) }
    assert_raises(RuntimeError) { TestCertificates.proof(row.merge("args" => ["other"]), 0) }
  end
end

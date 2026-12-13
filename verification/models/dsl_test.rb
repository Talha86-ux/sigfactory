# frozen_string_literal: true

# The command sampler must preserve correlations and reject incomplete
# evidence rather than broaden a type to admit a different declaration.
require "minitest/autorun"
require_relative "dsl"
require_relative "dsl_certificates"

class DSLTest < Minitest::Test
  def row(name, key)
    { "receiver" => "Post", "parent" => "Base", "name" => "belongs_to",
      "args" => [{ "literal" => ":#{name}" }], "keywords" => { key => { "literal" => "true" } },
      "effect" => true, "returned" => "Hash", "block" => false }
  end

  def test_keeps_options_attached_to_their_own_association
    rows = [row("user", "optional"), row("entry", "polymorphic")]
    rows.each { assert_nil DSL.specialize(_1) }
    rbs = DSL.render(rows)
    assert_equal DSLProof.observed(rows), DSLProof.emitted(rbs)
    refute_equal DSLProof.observed(rows), DSLProof.emitted(rbs.sub(":user", ":entry"))
    assert_raises(RuntimeError) { DSLProof.emitted(rbs.sub("optional:", "?optional:")) }
    assert_raises(RuntimeError) { DSLProof.emitted(rbs.sub("void", "untyped")) }
  end

  def test_skips_incomplete_evidence
    r = row("item", "optional")
    assert_equal "missing effect", DSL.specialize(r.merge("effect" => false))
    assert_equal "extension block", DSL.specialize(r.merge("block" => true))
    r["args"] << { "unsupported" => "Proc" }
    assert_equal "unsupported argument or scope", DSL.specialize(r)
    assert_empty DSL.render([r])
    assert_empty DSLProof.observed([r])
    assert_raises(RuntimeError) { DSL.spell("literal" => ":item | untyped") }
  end

  def test_requires_one_matching_definition_in_the_archive
    record = { "owner" => "Example", "name" => "attribute", "path" => "file.rb",
               "parameters" => [["req", "name"]], "digest" => "abc" }
    method = record.merge("visibility" => "public", "singleton" => false)
    gem = { "methods" => [method] }
    hashes = { "file.rb" => "abc" }
    DSL.match_source!(record, gem, hashes)
    assert_raises(RuntimeError) { DSL.match_source!(record, gem, { "file.rb" => "different" }) }
    assert_raises(RuntimeError) { DSL.match_source!(record.merge("parameters" => []), gem, hashes) }
    gem["methods"] << method
    assert_raises(RuntimeError) { DSL.match_source!(record, gem, hashes) }
  end
end

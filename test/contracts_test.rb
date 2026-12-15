# frozen_string_literal: true

require "test_helper"
require "sigfactory/contracts"

# Which shipped contracts stand on what a booted app answered, and the
# file they are shipped in.
class ContractsTest < Minitest::Test
  C = Sigfactory::Contracts

  FOLD = C::Premise.new(gem: "paper", path: "lib/paper/sheet.rb", key: "Paper::Sheet#fold@0", bodies: %w[aa bb])
  CREASE = C::Premise.new(gem: "paper", path: "lib/paper/sheet.rb", key: "Paper::Sheet#crease@0", bodies: %w[cc])
  INK = C::Premise.new(gem: "ink", path: "lib/ink.rb", key: "Ink.mix@0", bodies: %w[dd])
  FOLDS = C::Contract.new(name: "paper/folds", premises: [FOLD, CREASE],
                          typed: [C::Member.new(owner: "Paper::Sheet", name: "fold", type: "(::Integer) -> self")])
  INKS = C::Contract.new(name: "ink/mixes", premises: [INK, FOLD], typed: [])

  def body(premise, digest: premise.bodies.first, state: "active", detail: nil)
    Sigfactory::Facts::Body.new(gem: premise.gem, version: "1.0.0", path: premise.path, key: premise.key, digest: digest, state: state, detail: detail)
  end

  def test_the_app_is_asked_about_each_method_once_by_its_file
    assert_equal [C::Asked.new(gem: "ink", path: "lib/ink.rb", keys: ["Ink.mix@0"]),
                  C::Asked.new(gem: "paper", path: "lib/paper/sheet.rb", keys: ["Paper::Sheet#crease@0", "Paper::Sheet#fold@0"])],
                 C.asked([FOLDS, INKS])
    assert_empty C.asked([])
  end

  def test_facts_that_leave_out_a_method_have_to_be_read_again
    refute C.unanswered?([], nil)
    assert C.unanswered?([FOLDS], nil)
    assert C.unanswered?([FOLDS], [body(FOLD)])
    refute C.unanswered?([FOLDS], [body(FOLD), body(CREASE, state: "missing", digest: nil)])
  end

  def test_a_contract_stands_while_each_method_runs_a_body_that_was_checked
    standing = C.standing([FOLDS], [body(FOLD, digest: "bb"), body(CREASE)])
    assert_equal [true, []], [standing.first.stands?, standing.first.broken]
  end

  def test_a_premise_that_does_not_hold_says_why
    answers = [body(FOLD, digest: "ee"), body(CREASE, digest: "cc", state: "displaced", detail: "Loud is prepended and answers first")]
    folds, inks = C.standing([FOLDS, INKS], answers)
    assert_equal [C::Broken.new(premise: FOLD, state: "changed", detail: "ee"),
                  C::Broken.new(premise: CREASE, state: "displaced", detail: "Loud is prepended and answers first")], folds.broken
    assert_equal [C::Broken.new(premise: INK, state: "unanswered", detail: nil), C::Broken.new(premise: FOLD, state: "changed", detail: "ee")], inks.broken
    refute folds.stands?
  end

  def test_an_answer_with_no_digest_never_stands
    standing = C.standing([INKS], [body(INK, digest: nil), body(FOLD)])
    assert_equal [C::Broken.new(premise: INK, state: "changed", detail: nil)], standing.first.broken
  end

  def test_the_shipped_file_reads_back_as_it_was_written
    text = C.dump([INKS, FOLDS])
    assert_equal [INKS, FOLDS], C.read(text)
    assert_equal ["contracts", "digests", "sigfactory_contracts"], JSON.parse(text).keys.sort
    assert_equal text, C.dump(C.read(text))
  end

  def test_a_file_this_sigfactory_cannot_use_is_refused_with_the_place
    refusal = ->(text) { assert_raises(C::Invalid) { C.read(text) }.message }
    good = JSON.parse(C.dump([FOLDS]))
    assert_match(/\Acontracts: not JSON/, refusal.("{"))
    assert_equal "contracts: expected object, got []", refusal.("[]")
    assert_equal "contracts.sigfactory_contracts: format 0, but this sigfactory reads format 1", refusal.(JSON.generate(good.merge("sigfactory_contracts" => 0)))
    assert_equal %(contracts.digests: "tree-0", but this sigfactory writes tree-1), refusal.(JSON.generate(good.merge("digests" => "tree-0")))
    assert_equal "contracts.contracts[0].premises[1].bodies: expected string, got 3",
                 refusal.(JSON.generate(good.merge("contracts" => [good["contracts"][0].merge("premises" => [FOLD.to_h, CREASE.to_h.merge(bodies: [3])])])))
    assert_equal "contracts.contracts[0].typed: expected array, got nil", refusal.(JSON.generate(good.merge("contracts" => [good["contracts"][0].except("typed")])))
  end

  # Nothing is shipped until a contract of the pipeline is built into the
  # gem; what is shipped then must be a file this sigfactory reads.
  def test_what_is_shipped_reads
    assert_equal (File.file?(C::FILE) ? C.read(File.read(C::FILE, encoding: "UTF-8")) : []), C.shipped
  end
end

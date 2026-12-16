# frozen_string_literal: true

require "test_helper"
require "sigfactory/contracts"
require "hegel"

# Whatever the contracts and whatever the app answered: a contract stands
# when each required method runs a checked body. An optional owner can be
# unloaded. The app is asked about every such method, and the
# shipped file gives back what was written.
class ContractsPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  C = Sigfactory::Contracts
  SETTINGS = { test_cases: 200, seed: 7 }.freeze

  METHODS = [["paper", "lib/sheet.rb", "Sheet#fold@0"], ["paper", "lib/sheet.rb", "Sheet#crease@0"], ["paper", "lib/roll.rb", "Roll.cut@0"],
             ["ink", "lib/ink.rb", "Ink#mix@0"], ["ink", "lib/ink.rb", "Ink#mix@1"]].freeze
  DIGESTS = %w[aa bb cc dd].freeze
  STATES = Sigfactory::Facts::BODY_STATES

  def contracts(tc)
    tc.draw(arrays(sampled_from(%w[folds cuts mixes dries]), max_size: 4, unique: true)).map do |name|
      premises = tc.draw(arrays(sampled_from(METHODS), max_size: 4, unique: true)).map do |gem, path, key|
        C::Premise.new(gem: gem, path: path, key: key, where_loaded: tc.draw(sampled_from([true, false])), bodies: tc.draw(arrays(sampled_from(DIGESTS), max_size: 3, unique: true)))
      end
      members = tc.draw(arrays(sampled_from(%w[fold cut mix]), max_size: 2, unique: true)).map { C::Member.new(owner: name.capitalize, name: _1, gem: "paper", path: "lib/sheet.rb", shape: "()", type: "() -> ::String", defined_by: nil, statement: nil, reads: nil, reaches: nil, writers: [], generator: nil, expands: nil) }
      C::Contract.new(name: name, premises: premises, typed: members, guards: [], assumed: [])
    end
  end

  def answers(tc)
    tc.draw(subsequences(METHODS)).map do |gem, path, key|
      Sigfactory::Facts::Body.new(gem: gem, version: "1.0.0", path: path, key: key, digest: tc.draw(optional(sampled_from(DIGESTS))),
                                  state: tc.draw(sampled_from(STATES)), detail: nil)
    end
  end

  def test_a_contract_stands_exactly_when_every_method_runs_a_checked_body
    Hegel.test(**SETTINGS) do |tc|
      drawn = contracts(tc)
      bodies = answers(tc)
      by_key = bodies.to_h { [[_1.gem, _1.path, _1.key], _1] }
      standing = C.standing(drawn, bodies)
      assert_equal drawn, standing.map(&:contract)
      standing.each do |found|
        holds = found.contract.premises.select do |premise|
          answer = by_key[[premise.gem, premise.path, premise.key]]
          next true if premise.where_loaded && answer&.state == "unloaded"

          answer && answer.state == "active" && premise.bodies.include?(answer.digest)
        end
        assert_equal found.contract.premises - holds, found.broken.map(&:premise)
        assert_equal holds.size == found.contract.premises.size, found.stands?
      end
    end
  end

  def test_an_app_that_answered_what_was_asked_is_not_asked_again
    Hegel.test(**SETTINGS) do |tc|
      drawn = contracts(tc)
      asked = C.asked(drawn)
      assert_equal drawn.flat_map(&:premises).map { [_1.gem, _1.path, _1.key] }.uniq.sort, asked.flat_map { |row| row.keys.map { [row.gem, row.path, _1] } }.sort
      bodies = asked.flat_map do |row|
        row.keys.map { Sigfactory::Facts::Body.new(gem: row.gem, version: nil, path: row.path, key: _1, digest: nil, state: "missing", detail: "the bundle has no such gem") }
      end
      typed = C.typed(drawn).map { |owner, name| Sigfactory::Facts::TypedMethod.new(owner: owner, name: name, state: "unloaded", gem: nil, path: nil, defined_as: "none", defined_by: nil, reads: nil, ahead: []) }
      refute C.unanswered?(drawn, bodies, typed)
      assert C.unanswered?(drawn, bodies - [tc.draw(sampled_from(bodies))], typed) unless bodies.empty?
      assert C.unanswered?(drawn, bodies, typed - [tc.draw(sampled_from(typed))]) unless typed.empty?
    end
  end

  def test_the_shipped_file_gives_back_what_was_written
    Hegel.test(**SETTINGS) do |tc|
      drawn = contracts(tc)
      assert_equal drawn.sort_by(&:name), C.read(C.dump(drawn))
    end
  end
end

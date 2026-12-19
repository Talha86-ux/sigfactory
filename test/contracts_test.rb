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
                          typed: [C::Member.new(owner: "Paper::Sheet", name: "fold", gem: "paper", path: "lib/paper/sheet.rb", shape: "(untyped times)", type: "(::Integer times) -> ::Paper::Crease", defined_by: nil, statement: nil, reads: nil, reaches: nil, writers: [], generator: nil, expands: nil)], guards: [], assumed: [])
  INKS = C::Contract.new(name: "ink/mixes", premises: [INK, FOLD], typed: [], guards: [], assumed: [])

  def body(premise, digest: premise.bodies.first, state: "active", detail: nil)
    Sigfactory::Facts::Body.new(gem: premise.gem, version: "1.0.0", path: premise.path, key: premise.key, digest: digest, state: state, detail: detail)
  end

  def test_a_forwarding_method_is_followed_only_where_its_contract_stands
    sends = C::Contract.new(name: "paper/sends", premises: [FOLD, CREASE], typed: [], guards: [], assumed: [], forwards: ["Paper::Sheet#fold"])
    assert_nil C.unforwarded([FOLDS, sends], [body(FOLD), body(CREASE)], "Paper::Sheet#fold")
    assert_equal "no contract sigfactory ships says what Paper::Sheet#crease defines", C.unforwarded([FOLDS, sends], [], "Paper::Sheet#crease")
    assert_equal "sigfactory reads what Paper::Sheet#fold defines only while Paper::Sheet#crease of paper is the method it checked, " \
                 "and here the app's paper 1.0.0 has a body of that method that sigfactory has not checked",
                 C.unforwarded([sends], [body(FOLD), body(CREASE, digest: "zz")], "Paper::Sheet#fold")
    assert_equal [sends], C.read(C.dump([sends]))
  end

  # A method that only one version of the gem reaches holds where the
  # gem's file has no def of it, or the gem no such file, and nowhere
  # else that the app does not answer with a checked body.
  def test_a_premise_where_written_holds_where_the_file_has_no_def_of_it
    written = CREASE.with(where_written: true)
    assert_nil C.broken(written, body(CREASE, state: "unwritten", digest: nil, detail: "the file has no such def"))
    assert_nil C.broken(written, body(CREASE))
    assert_equal "unwritten", C.broken(CREASE, body(CREASE, state: "unwritten", digest: nil, detail: "the file has no such def"))&.state
    %w[missing unloaded displaced].each { assert_equal _1, C.broken(written, body(CREASE, state: _1, digest: nil))&.state }
    assert_equal "changed", C.broken(written, body(CREASE, digest: "zz"))&.state
    contract = FOLDS.with(premises: [FOLD, written])
    assert_equal [contract], C.read(C.dump([contract]))
  end

  def test_only_the_matching_caller_decides_whether_the_callee_is_needed
    render = "Paper::Sheet#fold"
    direct = C::Contract.new(name: "paper/direct", premises: [FOLD.with(bodies: ["aa"])], typed: [], guards: [], assumed: [], renders: [render])
    through = direct.with(name: "paper/through", premises: [FOLD.with(bodies: ["bb"]), CREASE])
    missing = body(CREASE, state: "missing", digest: nil)
    [direct, through].permutation.each do |paths|
      assert_nil C.unrendered(paths, [body(FOLD), missing], render)
      assert_match(/Paper::Sheet#crease/, C.unrendered(paths, [body(FOLD, digest: "bb"), missing], render))
      assert_nil C.unrendered(paths, [body(FOLD, digest: "bb"), body(CREASE)], render)
      refute_nil C.unrendered(paths, [body(FOLD, digest: "wrong"), body(CREASE)], render)
    end
  end

  def test_a_partial_is_read_in_the_view_that_renders_it_only_where_its_contract_stands
    renders = C::Contract.new(name: "paper/renders", premises: [FOLD], typed: [], guards: [], assumed: [], renders: ["Paper::Sheet#fold"])
    assert_nil C.unrendered([FOLDS, renders], [body(FOLD)], "Paper::Sheet#fold")
    assert_equal "no contract sigfactory ships says what Paper::Sheet#crease renders", C.unrendered([FOLDS, renders], [], "Paper::Sheet#crease")
    assert_equal "sigfactory reads the partial Paper::Sheet#fold renders only while Paper::Sheet#fold of paper is the method it checked, " \
                 "and here the app's paper 1.0.0 has a body of that method that sigfactory has not checked",
                 C.unrendered([renders], [body(FOLD, digest: "zz")], "Paper::Sheet#fold")
    assert_equal [renders], C.read(C.dump([renders]))
  end

  def test_a_rule_of_a_test_class_holds_only_where_its_contract_stands
    helpers = C::Contract.new(name: "paper/helper_tests", premises: [FOLD], typed: [], guards: [], assumed: [], helper_tests: ["Paper::TestCase"])
    routes = C::Contract.new(name: "paper/routed_tests", premises: [CREASE], typed: [], guards: [], assumed: [], routed_tests: ["Paper::TestCase"])
    assert_nil C.untested([FOLDS, helpers], [body(FOLD)], "Paper::TestCase")
    assert_equal "no contract sigfactory ships says which helper module a test below Paper::Other includes", C.untested([helpers], [body(FOLD)], "Paper::Other")
    assert_equal "sigfactory reads the helper a test below Paper::TestCase includes only while Paper::Sheet#fold of paper is the method it checked, " \
                 "and here the app's paper 1.0.0 has a body of that method that sigfactory has not checked",
                 C.untested([helpers], [body(FOLD, digest: "zz")], "Paper::TestCase")
    assert_nil C.unrouted([routes], [body(CREASE)], "Paper::TestCase")
    assert_equal "no contract sigfactory ships says that a test below Paper::TestCase answers the route helpers", C.unrouted([helpers], [body(FOLD)], "Paper::TestCase")
    assert_match(/\Asigfactory gives the route helpers to a test below Paper::TestCase only while Paper::Sheet#crease of paper/,
                 C.unrouted([routes], [body(CREASE, state: "unloaded", detail: "the app cannot load Paper::Sheet")], "Paper::TestCase"))
    assert_equal [helpers, routes], C.read(C.dump([helpers, routes]))
  end

  def test_the_app_is_asked_about_each_method_once_by_its_file
    assert_equal [C::Asked.new(gem: "ink", path: "lib/ink.rb", keys: ["Ink.mix@0"]),
                  C::Asked.new(gem: "paper", path: "lib/paper/sheet.rb", keys: ["Paper::Sheet#crease@0", "Paper::Sheet#fold@0"])],
                 C.asked([FOLDS, INKS])
    assert_empty C.asked([])
  end

  def held(owner, name) = Sigfactory::Facts::TypedMethod.new(owner: owner, name: name, state: "defined", gem: "paper", path: "lib/paper/sheet.rb", defined_as: "def", defined_by: nil, reads: nil, ahead: [])

  def test_facts_that_leave_out_a_method_have_to_be_read_again
    refute C.unanswered?([], nil, nil)
    assert C.unanswered?([FOLDS], nil, nil)
    assert C.unanswered?([FOLDS], [body(FOLD)], [held("Paper::Sheet", "fold")])
    bodies = [body(FOLD), body(CREASE, state: "missing", digest: nil)]
    refute C.unanswered?([FOLDS], bodies, [held("Paper::Sheet", "fold")])
    # A method the contracts type is asked about too.
    assert C.unanswered?([FOLDS], bodies, nil)
    assert C.unanswered?([FOLDS], bodies, [held("Paper::Sheet", "crease")])
    assert_equal [["Paper::Sheet", "fold", nil]], C.typed([FOLDS, INKS])
  end

  # A contract that assumes a premise the app says does not hold is kept,
  # marked with the sentence, and never stands, so its types stay untyped
  # and the methods it governs take no other type; a sentence no contract
  # assumes is named.
  def test_a_premise_the_app_says_does_not_hold_withdraws_its_contract
    flat = FOLDS.with(assumed: ["no sheet is folded twice", "ink dries"])
    wet = INKS.with(assumed: ["ink dries"])
    assert_equal [[flat, wet], []], C.withdraw([flat, wet], [])
    assert_equal [[flat.with(withdrawn: "no sheet is folded twice"), wet], []], C.withdraw([flat, wet], ["no sheet is folded twice"])
    assert_equal [[flat.with(withdrawn: "ink dries"), wet.with(withdrawn: "ink dries")], ["paper is white"]], C.withdraw([flat, wet], ["ink dries", "paper is white"])
    withdrawn = C.standing(C.withdraw([flat], ["ink dries"]).first, [body(FOLD, digest: "bb"), body(CREASE)]).first
    refute withdrawn.stands?
    assert_equal [C::Broken.new(premise: FOLD, state: "withdrawn", detail: "ink dries", version: nil)], withdrawn.broken
    assert_equal 'config/sigfactory.rb says that "ink dries" does not hold', withdrawn.broken.first.here
  end

  def test_a_contract_stands_while_each_method_runs_a_body_that_was_checked
    standing = C.standing([FOLDS], [body(FOLD, digest: "bb"), body(CREASE)])
    assert_equal [true, []], [standing.first.stands?, standing.first.broken]
  end

  def test_a_premise_that_does_not_hold_says_why
    answers = [body(FOLD, digest: "ee"), body(CREASE, digest: "cc", state: "displaced", detail: "Loud is prepended and answers first")]
    folds, inks = C.standing([FOLDS, INKS], answers)
    assert_equal [C::Broken.new(premise: FOLD, state: "changed", detail: "ee", version: "1.0.0"),
                  C::Broken.new(premise: CREASE, state: "displaced", detail: "Loud is prepended and answers first", version: "1.0.0")], folds.broken
    assert_equal [C::Broken.new(premise: INK, state: "unanswered", detail: nil, version: nil), C::Broken.new(premise: FOLD, state: "changed", detail: "ee", version: "1.0.0")], inks.broken
    refute folds.stands?
  end

  def test_an_answer_with_no_digest_never_stands
    standing = C.standing([INKS], [body(INK, digest: nil), body(FOLD)])
    assert_equal [C::Broken.new(premise: INK, state: "changed", detail: nil, version: "1.0.0")], standing.first.broken
  end

  def test_the_shipped_file_reads_back_as_it_was_written
    read = FOLDS.with(typed: [FOLDS.typed.first.with(reads: "@_fold")], assumed: ["a sheet is flat"])
    text = C.dump([INKS, read])
    assert_equal [INKS, read], C.read(text)
    assert_equal ["contracts", "digests", "sigfactory_contracts"], JSON.parse(text).keys.sort
    assert_equal text, C.dump(C.read(text))
  end

  def test_a_file_this_sigfactory_cannot_use_is_refused_with_the_place
    refusal = ->(text) { assert_raises(C::Invalid) { C.read(text) }.message }
    good = JSON.parse(C.dump([FOLDS]))
    assert_match(/\Acontracts: not JSON/, refusal.("{"))
    assert_equal "contracts: expected object, got []", refusal.("[]")
    assert_equal "contracts.sigfactory_contracts: format 0, but this sigfactory reads format 20", refusal.(JSON.generate(good.merge("sigfactory_contracts" => 0)))
    assert_equal %(contracts.digests: "tree-0", but this sigfactory writes tree-1), refusal.(JSON.generate(good.merge("digests" => "tree-0")))
    assert_equal "contracts.contracts[0].premises[1].bodies: expected string, got 3",
                 refusal.(JSON.generate(good.merge("contracts" => [good["contracts"][0].merge("premises" => [FOLD.to_h, CREASE.to_h.merge(bodies: [3])])])))
    assert_equal "contracts.contracts[0].typed: expected array, got nil", refusal.(JSON.generate(good.merge("contracts" => [good["contracts"][0].except("typed")])))
    assert_equal "contracts.contracts[0].typed[0].shape: expected string, got nil",
                 refusal.(JSON.generate(good.merge("contracts" => [good["contracts"][0].merge("typed" => [FOLDS.typed.first.to_h.except(:shape)])])))
    assert_equal "contracts.contracts[0].typed[0]: expected key reads",
                 refusal.(JSON.generate(good.merge("contracts" => [good["contracts"][0].merge("typed" => [FOLDS.typed.first.to_h.except(:reads)])])))
    assert_equal "contracts.contracts[0].assumed: expected array, got nil", refusal.(JSON.generate(good.merge("contracts" => [good["contracts"][0].except("assumed")])))
    twice = good["contracts"][0].merge("name" => "paper/folds again")
    assert_equal "contracts.contracts[1].typed[0]: Paper::Sheet#fold has a type at contracts.contracts[0].typed[0] already",
                 refusal.(JSON.generate(good.merge("contracts" => [good["contracts"][0], twice])))
    # Partial members of one method join, made for each value; a whole
    # type does not join them.
    partial = CURRENT.with(name: "seat_%{scope}", type: "(%{names}) -> ::%{model}", partial: true)
    seats = ->(member, name) { good["contracts"][0].merge("name" => name, "typed" => [member.to_h]) }
    read = C.read(JSON.generate(good.merge("contracts" => [seats.(partial, "paper/seats a"), seats.(partial.with(type: "(%{names}, *untyped) -> ::%{model}"), "paper/seats b")])))
    assert_equal [true, true], read.flat_map(&:typed).map(&:partial)
    assert_equal "contracts.contracts[1].typed[0]: Paper::Desk#seat_%{scope} has a type at contracts.contracts[0].typed[0] already",
                 refusal.(JSON.generate(good.merge("contracts" => [seats.(partial, "paper/seats a"), seats.(partial.with(partial: false), "paper/seats b")])))
  end

  # A library that makes a method for each of the app's values, as Devise
  # makes current_<scope> for each mapping, is shipped as a template.
  CURRENT = C::Member.new(owner: "Paper::Desk", name: "current_%{scope}", gem: "paper", path: "lib/paper/desk.rb", shape: "()", type: "() -> ::%{model}?",
                          defined_by: nil, statement: nil, reads: nil, reaches: "@current_%{scope}", writers: [], generator: "Paper::Desk.define_for@0", expands: "desk_seats")
  SIGNED = CURRENT.with(name: "%{scope}_seated?", type: "() -> bool", reaches: nil)
  DESKS = C::Contract.new(name: "paper/desks", premises: [FOLD], typed: [CURRENT, SIGNED], guards: [], assumed: [])
  SEATS = { "desk_seats" => [{ "scope" => "clerk", "model" => "Clerk" }, { "scope" => "chief", "model" => "Office::Chief" }] }.freeze

  def test_a_template_is_filled_once_for_each_value_the_app_gave
    filled = C.expand([DESKS, FOLDS], SEATS)
    assert_equal FOLDS, filled.last
    assert_equal [["current_clerk", "() -> ::Clerk?", "@current_clerk"], ["clerk_seated?", "() -> bool", nil],
                  ["current_chief", "() -> ::Office::Chief?", "@current_chief"], ["chief_seated?", "() -> bool", nil]].sort,
                 filled.first.typed.map { [_1.name, _1.type, _1.reaches] }.sort
    assert(filled.first.typed.all? { _1.expands.nil? && _1.generator == "Paper::Desk.define_for@0" })
    # No value, no member; a contract of templates alone then types nothing.
    assert_empty C.expand([DESKS], { "desk_seats" => [] }).first.typed
    assert_empty C.expand([DESKS], nil).first.typed
    # The app is asked to fill the template itself.
    assert_equal [["Paper::Desk", "%{scope}_seated?", "desk_seats"], ["Paper::Desk", "current_%{scope}", "desk_seats"]], C.typed([DESKS])
  end

  def test_facts_with_no_values_for_a_template_have_to_be_read_again
    bodies = [body(FOLD)]
    typed = [held("Paper::Desk", "current_clerk"), held("Paper::Desk", "clerk_seated?")]
    assert C.unanswered?([DESKS], bodies, typed, nil)
    assert C.unanswered?([DESKS], bodies, typed, SEATS)
    refute C.unanswered?([DESKS], bodies, typed, { "desk_seats" => [SEATS["desk_seats"].first] })
    refute C.unanswered?([DESKS], bodies, [], { "desk_seats" => [] })
  end

  def test_a_template_reads_back_and_names_its_values
    assert_equal [DESKS], C.read(C.dump([DESKS]))
    refusal = ->(member) { assert_raises(C::Invalid) { C.read(C.dump([DESKS.with(typed: [member])])) }.message }
    assert_match(/owner, name, type, or reaches holds %\{\.\.\.\} names the values it is filled with/, refusal.(CURRENT.with(expands: nil)))
    # A member that is no template and names an expansion is a gate: it
    # stands once where the app holds a value, and not where it holds none.
    gated = FOLDS.typed.first.with(expands: "desk_seats")
    assert_equal [DESKS.with(typed: [gated])], C.read(C.dump([DESKS.with(typed: [gated])]))
    assert_equal [gated.with(expands: nil)], C.filled(gated, { "desk_seats" => [{}] })
    assert_empty C.filled(gated, { "desk_seats" => [] })
    assert_match(/owner, name, or reaches holds %\{\.\.\.\} exactly when a generator makes the method/, refusal.(CURRENT.with(generator: nil)))
    # A plain def keeps its name, and only its type is filled.
    plain = FOLDS.typed.first.with(type: "() -> ::%{model}", expands: "desk_seats")
    assert_equal [DESKS.with(typed: [plain])], C.read(C.dump([DESKS.with(typed: [plain])]))
    assert_match(/owner, name, or reaches holds/, refusal.(plain.with(generator: "Paper::Desk.seat@0")))
  end

  # A class a library makes for each model, which answers the name with
  # the def of an ancestor, as a model's relation answers find_each with
  # the def of ActiveRecord::Batches.
  STACK = C::Member.new(owner: "%{model}::Pile", name: "stack", gem: "paper", path: "lib/paper/stacking.rb", shape: "()", type: "() { (::%{model}) -> void } -> nil",
                        defined_by: nil, statement: nil, reads: nil, reaches: nil, writers: [], generator: nil, expands: "models", answered_by: "Paper::Stacking")

  def test_a_class_made_for_each_value_is_answered_by_its_ancestor
    piles = C::Contract.new(name: "paper/piles", premises: [FOLD], typed: [STACK], guards: [], assumed: [])
    assert_equal [piles], C.read(C.dump([piles]))
    assert_equal({ ["%{model}::Pile", "stack"] => "Paper::Stacking" }, C.answering([piles]))
    filled = C.expand([piles], { "models" => [{ "model" => "Clerk" }] }).first.typed
    assert_equal [["Clerk::Pile", "stack", "() { (::Clerk) -> void } -> nil", "Paper::Stacking"]], filled.map { [_1.owner, _1.name, _1.type, _1.answered_by] }
    refusal = ->(member) { assert_raises(C::Invalid) { C.read(C.dump([piles.with(typed: [member])])) }.message }
    assert_match(/answered by Paper::Stacking has a template owner/, refusal.(STACK.with(owner: "Paper::Pile", type: "() -> nil", expands: nil)))
    assert_match(/answered by Paper::Stacking has a template owner/, refusal.(STACK.with(generator: "Paper::Stacking.pile@0")))
    assert_match(/answered by Paper::Stacking has a template owner/, refusal.(STACK.with(name: "stack_%{model}")))
    # A member whose arguments are a registry entry's keeps the name of
    # the entry, and only a member answered for each model has one.
    stacked = piles.with(typed: [STACK.with(type: "(?) -> nil", registry: "stack")])
    assert_equal ["stack"], C.read(C.dump([stacked])).first.typed.map(&:registry)
    assert_match(/names a registry entry is answered by an ancestor/, refusal.(CURRENT.with(registry: "stack")))
  end

  def test_the_types_name_the_classes_an_app_has_to_know

    members = [FOLDS.typed.first, C::Member.new(owner: "Ink", name: "mix", gem: "ink", path: "lib/ink.rb", shape: "()", type: "() { (::Ink::Drop) -> void } -> (::Array[::Ink::_Wet] | ::Paper::Crease | nil)", defined_by: nil, statement: nil, reads: nil, reaches: nil, writers: [], generator: nil, expands: nil)]
    assert_equal %w[Array Ink Ink::Drop Integer Paper::Crease], C.names(members)
    assert_empty C.names([])
  end

  # A member that names another shipped member's method among what its
  # type stands on loses its type when that one has none; its own method
  # and a method no member types do not count, and a chain falls one link
  # a round.
  def test_a_member_falls_with_a_member_it_reads_through
    fold = FOLDS.typed.first
    crease = fold.with(name: "crease", by: ["Paper::Sheet#crease", "Paper::Sheet#fold", "Ink.mix"])
    press = fold.with(name: "press", by: ["Paper::Sheet#press", "Paper::Sheet#crease"])
    members = [fold, crease, press]
    assert_empty C.withdrawn(members, members)
    assert_equal [[crease, fold]], C.withdrawn([crease, press], members)
    assert_equal [[press, crease]], C.withdrawn([press], members)
    assert_empty C.withdrawn([crease.with(by: ["Paper::Sheet#crease"])], members)
    # A member of a class made for each value that stands on a module's
    # def falls with the member of the same class that def answers.
    piled = STACK.with(owner: "Clerk::Pile", name: "pile", by: ["Paper::Stacking#pile", "Paper::Stacking#stack"], expands: nil)
    stack = STACK.with(owner: "Clerk::Pile", expands: nil)
    other = STACK.with(owner: "Chief::Pile", expands: nil)
    assert_empty C.withdrawn([piled, stack], [piled, stack, other])
    assert_equal [[piled, stack]], C.withdrawn([piled, other], [piled, stack, other])
    # by reads back as it was written.
    assert_equal [FOLDS.with(typed: members)], C.read(C.dump([FOLDS.with(typed: members)]))
  end

  # The file is built from the contract folders where sigfactory is built
  # (verification/contracts/shipped.rb), and this sigfactory reads it.
  def test_the_committed_file_is_what_is_shipped
    assert File.file?(C::FILE), "#{C::FILE} is missing"
    assert_equal C.read(File.read(C::FILE, encoding: "UTF-8")), C.shipped
  end
end

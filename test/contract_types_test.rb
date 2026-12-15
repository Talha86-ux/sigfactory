# frozen_string_literal: true

require "test_helper"
require "sigfactory/contracts"

# A type that a contract gives a library's method is written where the
# app's answers say that the app holds the method the type was checked
# for, and nowhere else. The contract here is invented; the method is
# Rails's own, as the shop's facts report it.
class ContractTypesTest < Minitest::Test
  C = Sigfactory::Contracts
  F = Sigfactory::Facts

  OWNER = "AbstractController::Base"
  PATH = "lib/abstract_controller/base.rb"
  PREMISE = C::Premise.new(gem: "actionpack", path: PATH, key: "#{OWNER}#controller_path@0", bodies: %w[aa])
  MEMBER = C::Member.new(owner: OWNER, name: "controller_path", gem: "actionpack", path: PATH, shape: "()", type: "() -> ::String", defined_by: nil, statement: nil)
  PATHS = C::Contract.new(name: "actionpack/controller_paths", premises: [PREMISE], typed: [MEMBER])

  FILE = "abstract_controller/base.rbs"
  UNTYPED = "  def controller_path: () ?{ (untyped) -> untyped } -> untyped\n"
  TYPED = "  def controller_path: () -> ::String\n"

  PROBE = <<~RUBY
    mailer = ReceiptMailer.new
    mailer.controller_path.fold
  RUBY
  REFUSED = ["app/probe.rb:2:23: [error] Type `::String` does not have method `fold`"].freeze

  # The shop's facts with the app's answers for the contract: by default
  # the ones under which it stands.
  def facts(body: {}, held: {}, base: Shop.facts)
    answer = { gem: "actionpack", version: "8.1.0", path: PATH, key: PREMISE.key, digest: "aa", state: "active", detail: nil }.merge(body)
    typed = { owner: OWNER, name: "controller_path", state: "defined", gem: "actionpack", path: PATH, defined_as: "def", defined_by: nil, ahead: [] }.merge(held)
    base.with(bodies: [F::Body.new(**answer)], typed_methods: [F::TypedMethod.new(**typed)])
  end

  def written(facts, contracts = [PATHS]) = Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines, contracts)

  # The owner's file as it is with no contract.
  def plain = @plain ||= written(Shop.facts, []).fetch(FILE)

  # Why the method stays untyped, as `sigfactory untyped` prints it.
  def reasons(facts, contracts = [PATHS])
    Sigfactory::Signatures.untyped(facts, Shop.declarations, Shop.outlines, contracts).filter_map { |owner, entry| entry.reason if owner == OWNER && entry.subject == "method controller_path" }
  end

  # What the person can do about it, as `sigfactory untyped` prints it.
  def fixes(facts, contracts = [PATHS])
    Sigfactory::Signatures.untyped(facts, Shop.declarations, Shop.outlines, contracts).filter_map { |owner, entry| entry.fix if owner == OWNER && entry.subject == "method controller_path" }
  end

  def ahead(name, kind) = F::Ahead.new(name: name, kind: kind)

  def test_a_contract_that_stands_types_its_method_and_nothing_else
    bare = written(Shop.facts, [])
    typed = written(facts)
    assert_includes plain, UNTYPED
    assert_equal plain.sub(UNTYPED, TYPED), typed.fetch(FILE)
    assert_equal bare.except(FILE), typed.except(FILE)
    assert_empty reasons(facts)
    assert_equal Sigfactory::Signatures.untyped(Shop.facts, Shop.declarations, Shop.outlines), Sigfactory::Signatures.untyped(facts, Shop.declarations, Shop.outlines, [PATHS])
  end

  def test_the_checker_reads_the_type_through_a_class_of_the_apps
    assert_empty Probe.check(PROBE).map(&:to_s)
    assert_equal REFUSED, Probe.check(PROBE, facts: facts, contracts: [PATHS]).map(&:to_s)
    # Facts with the answers and no contract are the facts of another
    # sigfactory's contract: nothing is typed by them.
    assert_empty Probe.check(PROBE, facts: facts).map(&:to_s)
  end

  def test_a_premise_that_does_not_hold_leaves_the_method_untyped_and_says_why
    frame = ->(here) { ["sigfactory types it only while #{OWNER}#controller_path of actionpack is the method it checked, and here #{here}, so it stays untyped"] }
    {
      { digest: "bb" } => "the app's actionpack 8.1.0 has a body of that method that sigfactory has not checked",
      { state: "displaced", detail: "LoudPath is prepended and answers first" } => "LoudPath is prepended and answers first",
      { state: "missing", digest: nil, detail: "the file has no such def" } => "the file has no such def",
      { state: "unread", digest: nil, detail: "a node this form does not know" } => "sigfactory cannot read that method in the app's actionpack (a node this form does not know)"
    }.each do |body, here|
      assert_equal plain, written(facts(body: body)).fetch(FILE), here
      assert_equal frame.(here), reasons(facts(body: body))
    end
    assert_equal frame.("the app has not answered for that method"), reasons(facts.with(bodies: []))
    assert_equal frame.("the app has not answered for that method"), reasons(Shop.facts)
    assert_equal ["update sigfactory; until it has checked this actionpack, the method stays untyped"], fixes(facts(body: { digest: "bb" }))
  end

  def test_another_method_under_the_name_leaves_it_untyped_and_says_why
    frame = ->(here) { ["sigfactory has a type for it, and here #{here}, so it stays untyped"] }
    {
      { state: "absent", gem: nil, path: nil } => "#{OWNER} does not define it itself",
      { gem: nil, path: "config/initializers/paths.rb" } => "it is defined in config/initializers/paths.rb, not in actionpack/#{PATH}",
      { gem: "loud_paths", path: "lib/loud_paths.rb" } => "it is defined in loud_paths/lib/loud_paths.rb, not in actionpack/#{PATH}",
      { gem: nil, path: nil } => "it is defined where Ruby names no file, not in actionpack/#{PATH}",
      { ahead: [ahead("LoudPath", "module")] } => "LoudPath answers the name ahead of #{OWNER}",
      { ahead: [ahead("Rails::MailersController", "class"), ahead(nil, "module")] } => "a module with no name answers the name ahead of #{OWNER}",
      { ahead: [ahead(nil, "singleton")] } => "a singleton with no name answers the name ahead of #{OWNER}",
      # A class the signatures know that does not carry the name: the
      # app says it answers, and nothing sigfactory writes says so.
      { ahead: [ahead("ActionMailer::Base", "class")] } => "ActionMailer::Base answers the name ahead of #{OWNER}"
    }.each do |held, here|
      assert_equal plain, written(facts(held: held)).fetch(FILE), here
      assert_equal frame.(here), reasons(facts(held: held))
    end
    assert_equal frame.("the app has not answered for it"), reasons(facts.with(typed_methods: nil))
    assert_equal ["declare controller_path on the app's class in the app's own signature files if you know its type there"],
                 fixes(facts(held: { ahead: [ahead("LoudPath", "module")] }))

    takes = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(shape: "(untyped format)", type: "(::Symbol format) -> ::String")])
    assert_equal frame.("it takes (), not (untyped format)"), reasons(facts, [takes])
    names = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(type: "() -> ::AbstractController::Path")])
    assert_equal frame.("its type names AbstractController::Path, which no signature the app reads declares"), reasons(facts, [names])
    assert_equal plain, written(facts, [names]).fetch(FILE)
  end

  # A subclass that defines the name itself carries its own member, so the
  # checker reads that one for the subclass and the contract's for the rest.
  def test_a_class_that_answers_the_name_itself_keeps_its_own_member
    own = F::Method.new(name: "controller_path", singleton: false, visibility: "public", parameters: [])
    mailer = Shop.facts.namespace("ReceiptMailer") or flunk("the shop has no ReceiptMailer")
    base = Shop.facts.with(namespaces: Shop.facts.namespaces.map { _1.name == "ReceiptMailer" ? mailer.with(defined_methods: mailer.defined_methods + [own]) : _1 })
    shadowed = facts(held: { ahead: [ahead("ReceiptMailer", "class"), ahead("Rails::MailersController", "class")] }, base: base)
    assert_includes written(shadowed).fetch(FILE), TYPED
    assert_empty Probe.check(PROBE, facts: shadowed, contracts: [PATHS]).map(&:to_s)
    assert_equal ["app/probe.rb:1:39: [error] Type `::String` does not have method `fold`"],
                 Probe.check("ActionMailer::Base.new.controller_path.fold\n", facts: shadowed, contracts: [PATHS]).map(&:to_s)
  end

  # The app's own signature of the owner is the app's word, and a method
  # the skeleton does not write has nothing to type.
  def test_a_contract_adds_nothing_to_what_the_skeleton_does_not_write
    elsewhere = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(owner: "AbstractController::Paths"), MEMBER.with(name: "controller_route"),
                                                                             MEMBER.with(name: "process_action"), MEMBER.with(owner: "Order", name: "total")])
    assert_equal written(Shop.facts, []), written(facts, [elsewhere])
    assert_equal Sigfactory::Signatures.untyped(Shop.facts, Shop.declarations, Shop.outlines), Sigfactory::Signatures.untyped(facts, Shop.declarations, Shop.outlines, [elsewhere])
  end

  # A method that a line such as `delegate` defines: the type stands only
  # where the app answers that same line, and a type of a def only where
  # the app answers a def.
  def test_the_line_that_defines_the_method_is_the_one_that_was_checked
    frame = ->(here) { ["sigfactory has a type for it, and here #{here}, so it stays untyped"] }
    line = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(defined_by: "dd", statement: "delegate :controller_path, to: :class")])
    statement = { defined_as: "statement", defined_by: "dd" }
    assert_equal plain.sub(UNTYPED, TYPED), written(facts(held: statement), [line]).fetch(FILE)
    assert_empty reasons(facts(held: statement), [line])
    other = "it is defined by another line of actionpack/#{PATH} than the one sigfactory checked"
    [{ defined_as: "statement", defined_by: "ee" }, { defined_as: "def", defined_by: nil }, { defined_as: "unread", defined_by: nil }].each do |held|
      assert_equal plain, written(facts(held: held), [line]).fetch(FILE), held.inspect
      assert_equal frame.(other), reasons(facts(held: held), [line])
    end
    no_def = "it is defined by a line of actionpack/#{PATH} that is no def of it"
    [statement, { defined_as: "unread", defined_by: nil }].each do |held|
      assert_equal plain, written(facts(held: held)).fetch(FILE), held.inspect
      assert_equal frame.(no_def), reasons(facts(held: held))
    end
  end
end

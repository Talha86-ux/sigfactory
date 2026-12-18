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
  MEMBER = C::Member.new(owner: OWNER, name: "controller_path", gem: "actionpack", path: PATH, shape: "()", type: "() -> ::String", defined_by: nil, statement: nil, reads: nil, reaches: nil, writers: [], generator: nil, expands: nil)
  PATHS = C::Contract.new(name: "actionpack/controller_paths", premises: [PREMISE], typed: [MEMBER], guards: [], assumed: [])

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
    typed = { owner: OWNER, name: "controller_path", state: "defined", gem: "actionpack", path: PATH, defined_as: "def", defined_by: nil, reads: nil, ahead: [] }.merge(held)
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

  # A member whose bodies call a method on self by its name stands on
  # what that method gives: an override the signatures do not show, as a
  # private one is not, leaves the member untyped. A module ahead counts
  # as read only where by: names its def of that name; one that by: names
  # for another method, as an app that reopens
  # ActionController::Instrumentation to define the status helper there,
  # holds a def nobody read. The owner's def must be the one read.
  def test_a_method_the_bodies_call_on_self_answered_ahead_leaves_it_untyped
    helper = "#{OWNER}#_path_of"
    read = C::Premise.new(gem: "actionpack", path: PATH, key: "#{helper}@0", bodies: %w[cc])
    calling = PATHS.with(premises: [PREMISE, read], typed: [MEMBER.with(by: ["#{OWNER}#controller_path", helper, "Chain#_path_of", "Loud#controller_path"], calls: [helper])])
    called = ->(ahead, at = {}) { F::TypedMethod.new(owner: OWNER, name: "_path_of", state: "defined", gem: "actionpack", path: PATH, defined_as: "def", defined_by: nil, reads: nil, ahead: ahead, **at) }
    with = lambda do |ahead, at = {}|
      base = facts
      body = F::Body.new(gem: "actionpack", version: "8.1.0", path: PATH, key: read.key, digest: "cc", state: "active", detail: nil)
      base.with(bodies: [*base.bodies, body], typed_methods: [*base.typed_methods, called.(ahead, at)])
    end
    frame = ->(here) { ["sigfactory has a type for it, and here #{here}, so it stays untyped"] }
    assert_includes C.typed([calling]), [OWNER, "_path_of", nil]
    assert_equal TYPED, written(with.([]), [calling]).fetch(FILE)[TYPED]
    assert_equal TYPED, written(with.([ahead("Chain", "module")]), [calling]).fetch(FILE)[TYPED]
    assert_equal plain, written(with.([ahead("ReceiptMailer", "class")]), [calling]).fetch(FILE)
    assert_equal frame.("ReceiptMailer answers _path_of ahead of #{OWNER}, which it calls on self"), reasons(with.([ahead("ReceiptMailer", "class")]), [calling])
    assert_equal plain, written(with.([ahead("Loud", "module")]), [calling]).fetch(FILE)
    assert_equal frame.("Loud answers _path_of ahead of #{OWNER}, which it calls on self"), reasons(with.([ahead("Loud", "module")]), [calling])
    assert_equal frame.("#{helper}, which it calls on self, is defined in config/initializers/paths.rb, not where the contract read it"),
                 reasons(with.([], { gem: nil, path: "config/initializers/paths.rb" }), [calling])
    unanswered = with.([]).then { _1.with(typed_methods: _1.typed_methods&.reject { |answer| answer.name == "_path_of" }) }
    assert_equal frame.("the app has not answered for #{helper}, which it calls on self"), reasons(unanswered, [calling])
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
      # The singleton of a class the signatures know, which they give no
      # method of that name of its own.
      { ahead: [ahead("ReceiptMailer", "singleton")] } => "the singleton of ReceiptMailer answers the name ahead of #{OWNER}",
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

    takes = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(shape: "(untyped format)", type: "(::Symbol format) -> ::String")], guards: [], assumed: [])
    assert_equal frame.("it takes (), not (untyped format)"), reasons(facts, [takes])
    names = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(type: "() -> ::AbstractController::Path")], guards: [], assumed: [])
    assert_equal frame.("its type names AbstractController::Path, which no signature the app reads declares"), reasons(facts, [names])
    assert_equal plain, written(facts, [names]).fetch(FILE)
  end

  # The singleton of a class that no signature declares is reached by no
  # checked call, and one whose signature declares the method itself
  # carries its own member, so neither keeps the type away.
  def test_a_singleton_no_checked_call_reaches_through_the_mixin_leaves_it_typed
    assert_includes written(facts(held: { ahead: [ahead("NoSignature::Grammar", "singleton")] })).fetch(FILE), TYPED
    assert_includes written(facts(held: { ahead: [ahead("ActionMailer::Base", "singleton")] })).fetch(FILE), TYPED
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
                                                                             MEMBER.with(name: "process_action"), MEMBER.with(owner: "Order", name: "total")], guards: [], assumed: [])
    assert_equal written(Shop.facts, []), written(facts, [elsewhere])
    assert_equal Sigfactory::Signatures.untyped(Shop.facts, Shop.declarations, Shop.outlines), Sigfactory::Signatures.untyped(facts, Shop.declarations, Shop.outlines, [elsewhere])
  end

  # A method that a line such as `delegate` defines: the type stands only
  # where the app answers that same line, and a type of a def only where
  # the app answers a def.
  def test_the_line_that_defines_the_method_is_the_one_that_was_checked
    frame = ->(here) { ["sigfactory has a type for it, and here #{here}, so it stays untyped"] }
    line = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(defined_by: "dd", statement: "delegate :controller_path, to: :class")], guards: [], assumed: [])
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
  # A type of Ruby's own reader of a variable is written where the app's
  # method reads that variable, wherever the line that made it is, and
  # nowhere a file of the app writes the variable too.
  def test_a_reader_is_typed_where_it_reads_the_variable_and_only_the_library_writes_it
    frame = ->(here) { ["sigfactory has a type for it, and here #{here}, so it stays untyped"] }
    reader = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(reads: "@_controller_path")], guards: [], assumed: ["a request is under way"])
    held = { gem: "activesupport", path: "lib/active_support/core_ext/module/attr_internal.rb", defined_as: "statement", defined_by: "ff", reads: "@_controller_path" }
    assert_equal plain.sub(UNTYPED, TYPED), written(facts(held: held), [reader]).fetch(FILE)
    assert_empty reasons(facts(held: held), [reader])
    assert_equal [["#{OWNER}#controller_path", "a request is under way"]], Sigfactory::Signatures.assumed(facts(held: held), Shop.declarations, Shop.outlines, [reader])
    assert_equal frame.("it is no attribute reader of @_controller_path, which the type is for"), reasons(facts(held: held.merge(reads: nil)), [reader])
    assert_equal frame.("it reads @controller_path, not @_controller_path"), reasons(facts(held: held.merge(reads: "@controller_path")), [reader])
    assert_empty Sigfactory::Signatures.assumed(facts(held: held.merge(reads: nil)), Shop.declarations, Shop.outlines, [reader])
    # A method of the same name that reads a variable is no def.
    assert_equal frame.("it is an attribute reader of @controller_path, not the method sigfactory checked"), reasons(facts(held: { reads: "@controller_path" }))

    app = { "@_controller_path" => "app/controllers/orders_controller.rb" }
    untyped = Sigfactory::Signatures.untyped(facts(held: held), Shop.declarations, Shop.outlines, [reader], written: app).select { |owner, entry| owner == OWNER && entry.subject == "method controller_path" }
    assert_equal [["sigfactory has a type for it as a reader of @_controller_path, and a file of the app writes @_controller_path (app/controllers/orders_controller.rb), so it stays untyped",
                   "leave @_controller_path to actionpack, or declare controller_path on the app's class in the app's own signature files if you know its type there"]],
                 untyped.map { [_2.reason, _2.fix] }
    assert_equal plain, Sigfactory::Signatures.of(facts(held: held), Shop.declarations, Shop.outlines, [reader], written: app).fetch(FILE)
    # A call of the app's of a public writer of the variable is a write too.
    pressed = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(reads: "@_controller_path", writers: ["controller_path="])], guards: [], assumed: [])
    called = { "controller_path=" => "app/controllers/orders_controller.rb" }
    untyped = Sigfactory::Signatures.untyped(facts(held: held), Shop.declarations, Shop.outlines, [pressed], written: called).select { |owner, entry| owner == OWNER && entry.subject == "method controller_path" }
    assert_equal [["sigfactory has a type for it as a reader of @_controller_path, and a file of the app calls controller_path= (app/controllers/orders_controller.rb), " \
                   "which writes any value it is given there, so it stays untyped",
                   "leave controller_path= to actionpack, or declare controller_path on the app's class in the app's own signature files if you know its type there"]],
                 untyped.map { [_2.reason, _2.fix] }
    assert_equal plain.sub(UNTYPED, TYPED), written(facts(held: held), [pressed]).fetch(FILE)
    # A method that reads the variable through the reader stands on the
    # same writes and calls, with no attribute reader of its own.
    line = { gem: "actionpack", path: PATH, defined_as: "statement", defined_by: "dd" }
    through = C::Contract.new(name: "paths", premises: [PREMISE], typed: [MEMBER.with(defined_by: "dd", statement: "delegate :controller_path, to: :paths", reaches: "@_controller_path", writers: ["controller_path="])], guards: [], assumed: [])
    assert_equal plain.sub(UNTYPED, TYPED), written(facts(held: line), [through]).fetch(FILE)
    reasons = ->(app) { Sigfactory::Signatures.untyped(facts(held: line), Shop.declarations, Shop.outlines, [through], written: app).select { |owner, entry| owner == OWNER && entry.subject == "method controller_path" }.map { _2.reason } }
    assert_equal ["sigfactory has a type for it as a method that reads @_controller_path, and a file of the app writes @_controller_path (app/controllers/orders_controller.rb), so it stays untyped"], reasons.(app)
    assert_equal ["sigfactory has a type for it as a method that reads @_controller_path, and a file of the app calls controller_path= (app/controllers/orders_controller.rb), " \
                  "which writes any value it is given there, so it stays untyped"], reasons.(called)
  end

  # A method a def of the library makes for each of the app's values is a
  # template filled with the value the facts hold, and is typed where the
  # app's method is one that def made, and nowhere a file of the app
  # writes the variable it keeps its value in.
  def test_a_made_method_is_typed_where_the_def_that_was_checked_made_it
    frame = ->(here) { ["sigfactory has a type for it, and here #{here}, so it stays untyped"] }
    template = MEMBER.with(name: "controller_%{scope}", type: "() -> ::%{model}", generator: "#{OWNER}.make@0", expands: "paths", reaches: "@controller_%{scope}")
    made = C::Contract.new(name: "paths", premises: [PREMISE], typed: [template], guards: [], assumed: ["each path is a String"])
    values = { "paths" => [{ "scope" => "path", "model" => "String" }] }
    held = { defined_as: "generated", defined_by: "#{OWNER}.make@0" }
    with = ->(found = held, expansions = values) { facts(held: found).with(expansions: expansions) }
    assert_equal plain.sub(UNTYPED, TYPED), written(with.(), [made]).fetch(FILE)
    assert_empty reasons(with.(), [made])
    assert_equal [["#{OWNER}#controller_path", "each path is a String"]], Sigfactory::Signatures.assumed(with.(), Shop.declarations, Shop.outlines, [made])
    # Another def made it, or a def of its own is there.
    [{ defined_as: "generated", defined_by: "#{OWNER}.other@0" }, { defined_as: "def", defined_by: nil }].each do |found|
      assert_equal plain, written(with.(found), [made]).fetch(FILE), found.inspect
      assert_equal frame.("it is not made by #{OWNER}.make of actionpack/#{PATH}, which the type was checked for"), reasons(with.(found), [made])
    end
    # A value the app did not give fills nothing.
    assert_equal plain, written(with.(held, { "paths" => [{ "scope" => "name", "model" => "String" }] }), [made]).fetch(FILE)
    assert_equal plain, written(with.(held, nil), [made]).fetch(FILE)
    # A model no signature knows is no type.
    unknown = { "paths" => [{ "scope" => "path", "model" => "Nowhere" }] }
    assert_equal frame.("its type names Nowhere, which no signature the app reads declares"), reasons(with.(held, unknown), [made])
    # A write of the app's to the variable it keeps its value in.
    app = { "@controller_path" => "app/controllers/orders_controller.rb" }
    untyped = Sigfactory::Signatures.untyped(with.(), Shop.declarations, Shop.outlines, [made], written: app).select { |owner, entry| owner == OWNER && entry.subject == "method controller_path" }
    assert_equal [["sigfactory has a type for it as a method that reads @controller_path, and a file of the app writes @controller_path (app/controllers/orders_controller.rb), so it stays untyped",
                   "leave @controller_path to actionpack, or declare controller_path on the app's class in the app's own signature files if you know its type there"]],
                 untyped.map { [_2.reason, _2.fix] }
  end

  # A partial member types only the calls that name its value: the
  # overloads of every value join, in the order of their text, and the
  # untyped overload of the method's shape comes last. A value whose type
  # does not hold drops its own overload alone.
  def test_partial_members_join_their_overloads_before_the_untyped_one
    template = MEMBER.with(name: "controller_%{scope}", type: "(%{names}) -> ::%{model}", generator: "#{OWNER}.make@0", expands: "paths", partial: true)
    made = C::Contract.new(name: "paths", premises: [PREMISE], typed: [template], guards: [], assumed: [])
    held = facts(held: { defined_as: "generated", defined_by: "#{OWNER}.make@0" })
    value = ->(names, model) { { "scope" => "path", "names" => names, "model" => model } }
    both = held.with(expansions: { "paths" => [value.(":spool", "String"), value.(":count", "Integer")] })
    joined = "  def controller_path: (:count) -> ::Integer | (:spool) -> ::String | () ?{ (untyped) -> untyped } -> untyped\n"
    assert_equal plain.sub(UNTYPED, joined), written(both, [made]).fetch(FILE)
    assert_empty reasons(both, [made])
    one = held.with(expansions: { "paths" => [value.(":spool", "String"), value.(":count", "Nowhere")] })
    assert_equal plain.sub(UNTYPED, "  def controller_path: (:spool) -> ::String | () ?{ (untyped) -> untyped } -> untyped\n"), written(one, [made]).fetch(FILE)
    assert_empty reasons(one, [made])
    none = held.with(expansions: { "paths" => [value.(":count", "Nowhere")] })
    assert_equal plain, written(none, [made]).fetch(FILE)
    assert_equal ["sigfactory has a type for it, and here its type names Nowhere, which no signature the app reads declares, so it stays untyped"], reasons(none, [made])
  end

  # A member whose type reads through a method another member types holds
  # only while that one holds: when the other stays untyped, so does it,
  # and it says which one it read through. The pair is invented.
  def test_a_member_that_reads_through_another_falls_with_it
    key = "#{OWNER}#inspect@0"
    shown = C::Member.new(owner: OWNER, name: "inspect", gem: "actionpack", path: PATH, shape: "()", type: "() -> ::String", defined_by: nil, statement: nil,
                          reads: nil, reaches: nil, writers: [], generator: nil, expands: nil, by: ["#{OWNER}#inspect", "#{OWNER}#controller_path"])
    inspected = C::Contract.new(name: "actionpack/inspected", premises: [C::Premise.new(gem: "actionpack", path: PATH, key: key, bodies: %w[cc])],
                                typed: [shown], guards: [], assumed: [])
    with = lambda do |path_digest|
      base = facts(body: { digest: path_digest })
      base.with(bodies: base.bodies + [base.bodies.first.with(key: key, digest: "cc")],
                typed_methods: base.typed_methods + [base.typed_methods.first.with(name: "inspect")])
    end
    shown_typed = "  def inspect: () -> ::String\n"
    shown_untyped = "  def inspect: () ?{ (untyped) -> untyped } -> untyped\n"
    assert_equal plain.sub(UNTYPED, TYPED).sub(shown_untyped, shown_typed), written(with.("aa"), [PATHS, inspected]).fetch(FILE)
    # controller_path loses its premise, and inspect falls with it.
    assert_equal plain, written(with.("bb"), [PATHS, inspected]).fetch(FILE)
    untyped = Sigfactory::Signatures.untyped(with.("bb"), Shop.declarations, Shop.outlines, [PATHS, inspected]).select { |owner, entry| owner == OWNER && entry.subject == "method inspect" }
    assert_equal [["its type reads through `#{OWNER}#controller_path`, which stays untyped here, so it does not hold either",
                   "give `#{OWNER}#controller_path` its type, and this one follows"]], untyped.map { [_2.reason, _2.fix] }
    # The order of the contracts does not decide it.
    assert_equal plain, written(with.("bb"), [inspected, PATHS]).fetch(FILE)
  end
end

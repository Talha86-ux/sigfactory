# frozen_string_literal: true

require "test_helper"
require "sigfactory/contracts"

# A guard of a contract, a library's callback that stops a request unless
# its reader holds a value, stands where the app's answers say the reader
# and the test are the methods the library's def made, and nothing
# answers them ahead of it. The signatures then declare the interface the
# guarded defs read self through. The library, its module, and the
# contract are invented, laid over the shop's facts.
class GuardTypesTest < Minitest::Test
  C = Sigfactory::Contracts
  F = Sigfactory::Facts

  OWNER = "Teller::Helpers"
  PATH = "lib/teller/helpers.rb"
  MAKER = "Teller::Helpers.define_helpers@0"
  PREMISE = C::Premise.new(gem: "teller", path: PATH, key: MAKER, bodies: %w[aa])
  GUARD = C::Guard.new(owner: OWNER, gem: "teller", path: PATH, callback: "authenticate_%{scope}!", callback_shape: "(?untyped opts)",
                       reader: "current_%{scope}", test: "%{scope}_signed_in?", type: "() -> ::%{model}", clears: %w[sign_out],
                       calls: %w[on_duty?], kept: "@current_%{scope}", generator: MAKER, expands: "tellers")
  TELLERS = C::Contract.new(name: "teller/helpers", premises: [PREMISE], typed: [], guards: [GUARD], assumed: ["a session holds one customer"])
  INTERFACE = <<~RBS
    module Sigfactory
      module Guards
        interface _AuthenticateCustomer
          def current_customer: () -> ::Customer
        end
      end
    end
  RBS

  NAMES = { "authenticate_customer!" => [F::Parameter.new(kind: "opt", name: "opts")], "current_customer" => [], "customer_signed_in?" => [], "on_duty?" => [] }.freeze

  # The shop's facts with the library's module and the app's answers for
  # it: by default the ones under which the guard stands.
  def facts(body: {}, held: {})
    methods = NAMES.map { |name, parameters| F::Method.new(name:, singleton: false, visibility: "public", parameters:) }
    namespace = F::Namespace.new(name: OWNER, kind: "module", superclass: nil, includes: [], extends: [], self_type: nil, constants: [], defined_methods: methods,
                                 record: nil, url_helpers: nil, generated_methods: [], mailer_prefixes: [], mailer_actions: [], prepends: [], gem_methods: [])
    answer = { gem: "teller", version: "1.0.0", path: PATH, key: MAKER, digest: "aa", state: "active", detail: nil }.merge(body)
    typed = NAMES.keys.map do |name|
      F::TypedMethod.new(owner: OWNER, name:, state: "defined", gem: "teller", path: PATH, defined_as: "generated", defined_by: MAKER, reads: nil, ahead: [],
                         **held.fetch(name, {}))
    end
    Shop.facts.with(outside: [*Shop.facts.outside, F::Outside.new(library: "teller", namespace:)], bodies: [F::Body.new(**answer)], typed_methods: typed,
                    expansions: { "tellers" => [{ "scope" => "customer", "model" => "Customer" }] })
  end

  def guards(facts, written: {}) = Sigfactory::Signatures.guards(facts, Shop.declarations, Shop.outlines, [TELLERS], written:)

  def reasons(facts, written: {})
    Sigfactory::Signatures.untyped(facts, Shop.declarations, Shop.outlines, [TELLERS], written:).filter_map do |owner, entry|
      entry.reason if owner == OWNER && entry.subject.start_with?("guard ")
    end
  end

  def test_a_guard_that_stands_is_handed_over_with_its_interface
    assert_equal [Sigfactory::Guards::Guard.new(callback: "authenticate_customer!", reader: "current_customer", test: "customer_signed_in?",
                                                type: "::Sigfactory::Guards::_AuthenticateCustomer", clears: %w[sign_out], kept: "@current_customer", library: true, owner: OWNER)],
                 guards(facts)
    assert_equal "#{Sigfactory::Signatures::HEADER}#{INTERFACE}", Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines, [TELLERS]).fetch("_guards.rbs")
    assert_empty reasons(facts)
    assert_equal [["#{OWNER}#authenticate_customer!", "a session holds one customer"]], Sigfactory::Signatures.assumed(facts, Shop.declarations, Shop.outlines, [TELLERS])
  end

  # The reader a guard reads is written pure, so the checker keeps what a
  # test of it found for the reads after the test. Without the guard the
  # same type is not.
  def test_the_reader_of_a_guard_that_stands_is_written_pure
    reader = C::Member.new(owner: OWNER, name: "current_%{scope}", gem: "teller", path: PATH, shape: "()", type: "() -> ::%{model}?", defined_by: nil,
                           statement: nil, reads: nil, reaches: "@current_%{scope}", writers: [], generator: MAKER, expands: "tellers", by: [])
    lines = ->(guards) do
      contract = TELLERS.with(typed: [reader], guards:)
      Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines, [contract]).values.join.lines.grep(/def current_customer:/).map(&:strip)
    end

    assert_includes lines.call([GUARD]), "%a{pure} def current_customer: () -> ::Customer?"
    assert_includes lines.call([]), "def current_customer: () -> ::Customer?"
    refute lines.call([]).any? { _1.start_with?("%a{pure}") }
  end

  def test_a_callback_of_the_apps_own_class_leaves_the_guard_to_that_body
    held = { "authenticate_customer!" => { ahead: [F::Ahead.new(name: "ApplicationController", kind: "class")] } }

    assert_equal [false], guards(facts(held:)).map(&:library)
  end

  # The library's callback calls a method of its module on self, so a
  # class of the app that answers it ahead changes what the callback
  # does: its body is then the app's, and only Guards' one statement
  # can guard.
  def test_a_method_the_callback_calls_that_the_app_answers_leaves_the_guard_to_the_app
    held = { "on_duty?" => { ahead: [F::Ahead.new(name: "ApplicationController", kind: "class")] } }

    assert_equal [false], guards(facts(held:)).map(&:library)
    assert_includes reasons(facts(held:)).first, "here something answers on_duty? ahead of #{OWNER}"
  end

  def test_a_guard_stands_only_where_the_reader_and_the_test_are_the_librarys
    {
      { body: { digest: "bb" } } => "only while Teller::Helpers.define_helpers of teller is the method it checked, and here the app's teller 1.0.0 has a body of that method that sigfactory has not checked",
      { held: { "current_customer" => { ahead: [F::Ahead.new(name: "Teller::Override", kind: "module")] } } } =>
        "current_customer is what it checked, and here something answers current_customer ahead of #{OWNER}",
      { held: { "customer_signed_in?" => { defined_as: "def", defined_by: nil } } } =>
        "customer_signed_in? is what it checked, and here it is not made by Teller::Helpers.define_helpers of teller/#{PATH}, which the type was checked for"
    }.each do |options, reason|
      assert_empty guards(facts(**options)), reason
      assert_equal 1, reasons(facts(**options)).size, reason
      assert_includes reasons(facts(**options)).first, reason
    end
  end

  def test_a_write_of_the_apps_to_the_kept_variable_takes_the_guard_away
    written = { "@current_customer" => "app/controllers/orders_controller.rb" }

    assert_empty guards(facts, written:)
    assert_includes reasons(facts, written:).first, "a file of the app writes @current_customer (app/controllers/orders_controller.rb)"
  end

  def test_the_app_is_asked_about_the_three_names
    assert_equal [[OWNER, "%{scope}_signed_in?", "tellers"], [OWNER, "authenticate_%{scope}!", "tellers"], [OWNER, "current_%{scope}", "tellers"], [OWNER, "on_duty?", "tellers"]],
                 C.typed([TELLERS])
  end

  def test_the_shipped_file_keeps_the_guard
    assert_equal [TELLERS], C.read(C.dump([TELLERS]))
    assert_raises(C::Invalid) { C.read(C.dump([TELLERS.with(guards: [GUARD.with(expands: nil)])])) }
  end
end

# frozen_string_literal: true

require "test_helper"
require "sigfactory/contracts"
require "hegel"

# Whatever the app answered for a contract: the signatures are the ones
# with no contract, but for the one line of the method it types, and that
# line is typed exactly when every answer is the one the type was checked
# for. An untyped line always comes with its reason.
class ContractTypesPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  C = Sigfactory::Contracts
  F = Sigfactory::Facts

  # Each case writes the shop's signatures once, which takes half a second.
  SETTINGS = { test_cases: 30, seed: 11 }.freeze

  OWNER = "AbstractController::Base"
  PATH = "lib/abstract_controller/base.rb"
  PREMISE = C::Premise.new(gem: "actionpack", path: PATH, key: "#{OWNER}#controller_path@0", bodies: %w[aa bb])
  MEMBER = C::Member.new(owner: OWNER, name: "controller_path", gem: "actionpack", path: PATH, shape: "()", type: "() -> ::String", defined_by: nil, statement: nil, reads: nil)
  PATHS = C::Contract.new(name: "actionpack/controller_paths", premises: [PREMISE], typed: [MEMBER], assumed: [])
  FILE = "abstract_controller/base.rbs"
  UNTYPED = "  def controller_path: () ?{ (untyped) -> untyped } -> untyped\n"
  TYPED = "  def controller_path: () -> ::String\n"

  # What can stand ahead of the owner, and whether the type survives it:
  # only a class that no signature of the shop knows does not stand in
  # the type's way.
  AHEAD = [[F::Ahead.new(name: "Rails::MailersController", kind: "class"), true], [F::Ahead.new(name: "ActionMailer::Base", kind: "class"), false],
           [F::Ahead.new(name: "LoudPath", kind: "module"), false], [F::Ahead.new(name: nil, kind: "module"), false],
           [F::Ahead.new(name: nil, kind: "singleton"), false]].freeze

  def plain = @plain ||= Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines)

  def test_the_method_is_typed_exactly_when_every_answer_is_the_checked_one
    Hegel.test(**SETTINGS) do |tc|
      state = tc.draw(sampled_from(%w[active active active] + F::BODY_STATES))
      digest = tc.draw(sampled_from(%w[aa bb cc]))
      body = (F::Body.new(gem: "actionpack", version: "8.1.0", path: PATH, key: PREMISE.key, digest: digest, state: state, detail: nil) if tc.draw(integers(min_value: 0, max_value: 9)) > 0)
      defined = tc.draw(sampled_from(%w[defined defined defined absent unloaded]))
      gem, path = tc.draw(sampled_from([["actionpack", PATH], ["actionpack", PATH], ["actionpack", PATH], ["actionpack", "lib/abstract_controller.rb"], [nil, PATH], [nil, nil]]))
      ahead = tc.draw(subsequences(AHEAD))
      defined_as, defined_by = tc.draw(sampled_from([["def", nil], ["def", nil], ["statement", "dd"], ["statement", "ee"], ["unread", nil], ["none", nil]]))
      reads = tc.draw(sampled_from([nil, nil, "@_controller_path", "@controller_path"]))
      held = (F::TypedMethod.new(owner: OWNER, name: "controller_path", state: defined, gem: gem, path: path, defined_as: defined_as, defined_by: defined_by, reads: reads, ahead: ahead.map(&:first)) if tc.draw(integers(min_value: 0, max_value: 9)) > 0)
      kind = tc.draw(sampled_from(%i[def line reader]))
      member = case kind
               when :line then MEMBER.with(defined_by: "dd", statement: "delegate :controller_path, to: :class")
               when :reader then MEMBER.with(reads: "@_controller_path")
               else MEMBER
               end
      contract = PATHS.with(typed: [member], assumed: ["a request is under way"])
      app_writes = tc.draw(booleans) ? { "@_controller_path" => "app/models/order.rb" } : {}
      facts = Shop.facts.with(bodies: body ? [body] : nil, typed_methods: held ? [held] : nil)

      defines = case kind
                when :reader then reads == "@_controller_path" && app_writes.empty?
                when :line then reads.nil? && [gem, path] == ["actionpack", PATH] && [defined_as, defined_by] == ["statement", "dd"]
                else reads.nil? && [gem, path] == ["actionpack", PATH] && defined_as == "def"
                end
      checked = !body.nil? && state == "active" && %w[aa bb].include?(digest) && !held.nil? && defined == "defined" && ahead.all?(&:last) && defines
      writer = Sigfactory::Signatures::Writer.new(facts, Shop.declarations, Shop.outlines, [contract], written: app_writes)
      written = writer.files
      assert_equal plain.except(FILE), written.except(FILE)
      assert_equal plain.fetch(FILE).sub(UNTYPED, checked ? TYPED : UNTYPED), written.fetch(FILE)
      reasons = writer.untyped.select { |owner, entry| owner == OWNER && entry.subject == "method controller_path" }
      assert_equal checked ? 0 : 1, reasons.size
      # What the type takes for granted is printed where it is written.
      assert_equal(checked ? [["#{OWNER}#controller_path", "a request is under way"]] : [], writer.assumed)
    end
  end
end

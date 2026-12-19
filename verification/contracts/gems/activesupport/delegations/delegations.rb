# frozen_string_literal: true

# The contract of a delegate line in an application: `delegate :name,
# to: :target` defines a method that calls name once on the target with
# every argument and the block and returns what it returns. README.md
# beside this file says what it stands on.
#
# Boundary: this file reads what the conformance saw. It writes no
# signature: the gem types such a method by the method it calls, in the
# rounds that read the app's own methods. It loads no gem of the
# application; delegations_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class Delegations < Contract
    about "A delegate line of the application: each method it names calls the same name once on the target with the same " \
      "arguments and block and returns what it returns; with allow_nil it returns nil for a nil target, without it it raises, " \
      "unless nil answers the name itself."
    after "flash_and_session"

    stands_on "activesupport",
      "lib/active_support/core_ext/module/delegation.rb" => ["def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"],
      "lib/active_support/delegation.rb" => ["ActiveSupport::Delegation::<<self#generate: owner.module_eval(method_def.join(\";\"), file, line)"]
    at_run_time "the delegate's target", free: "the target is what the method or the instance variable that to: names gives at " \
      "the call, and the gem follows it only where it decided that one's type"
    at_run_time "the target's method", free: "the delegate calls the name on the target, and the gem types it by that class's own " \
      "method of the name"
    # It calls delegates of each kind on objects of its own.
    observed_by "delegations_conformance"
    assumes "no file of the application defines a method of the same name on the class again after the delegate line"

    BY = ["Module#delegate", "ActiveSupport::Delegation::<<self#generate"].freeze
    forwards BY.first, by: BY

    # What the conformance must see for each kind of delegate.
    SAME = {
      "to a method" => true, "to an instance variable" => true, "arguments and a block" => true, "a prefix" => true,
      "allow_nil with a nil target gives nil" => true, "a nil target without allow_nil raises" => true,
      "a nil target answers a name nil has" => true, "the target is called once" => true
    }.freeze
    SEEN = { "same" => SAME }.freeze

    # The kinds as Lean names them.
    KINDS = {
      "to a method" => ".toMethod", "to an instance variable" => ".toVariable",
      "arguments and a block" => ".argumentsAndABlock", "a prefix" => ".prefixed",
      "allow_nil with a nil target gives nil" => ".allowNilGivesNil", "a nil target without allow_nil raises" => ".noAllowNilRaises",
      "a nil target answers a name nil has" => ".nilAnswers", "the target is called once" => ".calledOnce"
    }.freeze

    # Lean decides what the conformance saw for each kind of delegate
    # against the model of the generated method.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations").fetch("same").map { |kind, same| lean.tuple(KINDS.fetch(kind, ".other"), same.to_s) }
      lean.decide "agrees", lean.list(seen), about: "Each kind of delegate gave what the target's method gave, nil for allow_nil, or raised."
    end

    def self.write(page)
      page.observed(**SEEN)
    end
  end
end

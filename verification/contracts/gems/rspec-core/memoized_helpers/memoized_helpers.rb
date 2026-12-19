# frozen_string_literal: true

# The contract of RSpec's memoized helpers: `let(:name) { ... }` defines a
# method of the group that stores what the block gives on its first call
# and returns it, and let!, subject, and subject! define theirs with let.
# README.md beside this file says what it stands on.
#
# Boundary: this file reads what the conformance saw. It writes no
# signature: the gem types such a method by the value the checker gives
# its block, in the rounds that read the checked files. It loads no gem of
# the application; memoized_helpers_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class MemoizedHelpers < Contract
    about "RSpec's memoized helpers: let, let!, subject, and subject! define a method of the example group that stores what " \
      "the block written with the call gives on the method's first call in an example, and returns it then and after."

    stands_on "rspec-core", "lib/rspec/core/memoized_helpers.rb" => [
      "RSpec::Core::MemoizedHelpers::ClassMethods#let: our_module.__send__(:define_method, name, &block)",
      "RSpec::Core::MemoizedHelpers::ClassMethods#let!: let(name, &block)",
      "RSpec::Core::MemoizedHelpers::ClassMethods#subject: alias_method :subject, name",
      "RSpec::Core::MemoizedHelpers::ClassMethods#subject!: subject(name, &block)",
      "RSpec::Core::MemoizedHelpers::ThreadsafeMemoized#fetch_or_store: @memoized.fetch(key) { @memoized[key] = yield }",
      "RSpec::Core::MemoizedHelpers::NonThreadSafeMemoized#fetch_or_store: @memoized.fetch(key) { @memoized[key] = yield }",
      "RSpec::Core::MemoizedHelpers#__init_memoized: @__memoized = if RSpec.configuration.threadsafe?"
    ]
    at_run_time "RSpec.configuration.threadsafe?", guarded: "either answer makes an object whose fetch_or_store returns the value it stored, " \
      "or the block's value when it stores it"
    at_run_time "the block", free: "the gem types the method by the value the checker gives the block written with the call, and " \
      "leaves it untyped where the block leaves early, calls super, yields, reads a local of the group's body, or writes a local again " \
      "where the checker does not follow"
    # It defines each kind of memoized helper on a made-up group and calls
    # the methods on an instance of it.
    observed_by "memoized_helpers_conformance", on: :archives
    assumes "no example calls a memoized helper in a before(:context) or after(:context) hook, where rspec-core raises instead",
      "no file of the application defines a method of the same name on the group again, other than with a memoized helper or a def the text shows"

    BY = %w[
      RSpec::Core::MemoizedHelpers::ClassMethods#let
      RSpec::Core::MemoizedHelpers::ClassMethods#let!
      RSpec::Core::MemoizedHelpers::ClassMethods#subject
      RSpec::Core::MemoizedHelpers::ClassMethods#subject!
      RSpec::Core::MemoizedHelpers::ThreadsafeMemoized#fetch_or_store
      RSpec::Core::MemoizedHelpers::NonThreadSafeMemoized#fetch_or_store
      RSpec::Core::MemoizedHelpers#__init_memoized
    ].freeze
    forwards BY.first, by: BY

    # What the conformance must see: for each kind of helper, whether the
    # method gave the very object the block gave.
    SAME = {
      "let" => true, "let, called again" => true, "let with the example as the block's argument" => true, "let!" => true,
      "subject" => true, "a named subject" => true, "subject under a named subject" => true, "subject!" => true,
      "a nested group's let of the same name" => true, "the outer group's let beside it" => true,
      "a later let of the same name" => true, "let when the configuration is not threadsafe" => true
    }.freeze
    SEEN = { "same" => SAME }.freeze

    # Lean decides what the conformance saw for each kind of helper against
    # the kinds the contract names.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations").fetch("same").map { |kind, same| lean.tuple(lean.string(kind), (same == true).to_s) }
      lean.decide "agrees", lean.list(SAME.keys.map { lean.string(_1) }), lean.list(seen),
        about: "Each kind of memoized helper gave the very object its block gave."
    end

    def self.write(page)
      page.observed(**SEEN)
    end
  end
end

# frozen_string_literal: true

# Expose the base of a custom cop before the application skeletons run.
# They alone decide which application bodies can be declared.

require_relative "../../../contract"

module Contracts
  class CopBase < Contract
    about "A custom cop inherits add_offense from the locked RuboCop base."
    after "model_queries"
    stands_on "rubocop", "lib/rubocop/cop/base.rb" => []
    derives "the public method owner and parameters from a fresh subclass of the locked base"
    observed_by "cop_base_conformance", on: :target
    at_run_time "the cop registry and current offenses", free: "registration and duplicate offenses do not change the parameters"
    assumes "the application leaves the RuboCop namespace and base methods in place"

    BASE = "RuboCop::Cop::Base"
    CALL = "(untyped, ?message: untyped, ?severity: untyped) ?{ (?) -> untyped } -> untyped"

    def self.write(page)
      seen = page.observed
      page.stop("unknown cop base or parameters") unless seen["inherited"] && seen["parameters"] == %w[req key:message key:severity block]
      page.add(<<~RBS)
        module ::RuboCop
        end
        module ::RuboCop::Cop
        end
        class ::RuboCop::Cop::Base
          def add_offense: #{CALL}
        end
      RBS
      page.note(verified_bases: [BASE])
    end

    def self.examples(probe, report)
      probe.accepts "RuboCop::Cop::Base.new.add_offense(nil)", as: "untyped"
      probe.refuses "Object.new.add_offense(nil)", as: "untyped", because: "Ruby::NoMethod"
    end

    def self.certify(lean, report, signatures)
      seen = report.fetch("observations")
      observed = seen.fetch("inherited") && seen.fetch("parameters") == %w[req key:message key:severity block]
      written = signatures.overloads(BASE, :add_offense, kind: :instance) == [CALL]
      lean.decide "inheritedCall", observed, written, report.fetch("verified_bases") == [BASE], about: BASE
    end
  end
end

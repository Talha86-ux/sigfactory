# frozen_string_literal: true

# A literal declaration adds a matcher to the module that receives it.
# The checked files supply the names. The contract promises no result
# type for a matcher and never runs a declaration from the app.
require_relative "../../../contract"

module Contracts
  class CustomMatchers < Contract
    about "The matcher methods that a spec defines on RSpec::Matchers by name."

    stands_on "rspec-expectations",
      "lib/rspec/matchers.rb" => ["RSpec::Matchers.alias_matcher: super(*args, &block)"],
      "lib/rspec/matchers/dsl.rb" => [
        "RSpec::Matchers::DSL#define: define_method name do |*expected, &block_arg|",
        "RSpec::Matchers::DSL::Matcher#initialize: RSpec::Support::WithKeywordsWhenNeeded.class_exec(klass, *expected, &declarations)",
        "RSpec::Matchers::DSL::Matcher#actual_arg_for: block.arity.zero? ? [] : [@actual]",
        "RSpec::Matchers::DSL::Macros#match: super(*actual_arg_for(match_block))",
        "RSpec::Matchers::DSL::Macros#failure_message: define_user_override(__method__, definition)",
        "RSpec::Matchers::DSL::Macros#define_user_override: @user_method_defs.__send__(:define_method, method_name, &user_def)",
        "RSpec::Matchers::DSL#define_negated_matcher: alias_matcher(negated_name, base_name, :klass => AliasedNegatedMatcher, &description_override)",
        "RSpec::Matchers::DSL#alias_matcher: define_method(new_name) do |*args, &block|"
      ]
    stands_on "rspec-support", "lib/rspec/support/with_keywords_when_needed.rb" => [
      "RSpec::Support::WithKeywordsWhenNeeded#class_exec: if MethodSignature.new(block).has_kw_args_in?(args)"
    ]
    observed_by "custom_matchers_conformance"
    at_run_time "the name passed to the DSL", free: "the checked file gives the literal name and no computed name is declared"
    assumes "the spec loads its matcher declarations before using them and does not replace RSpec::Matchers or the DSL"

    TYPE = "(*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped"
    DEFINE = "RSpec::Matchers::DSL#define"
    NEGATE = "RSpec::Matchers::DSL#define_negated_matcher"
    # Registration alone does not tell us which object runs a block.
    forwards "RSpec::Matchers::DSL::Matcher#initialize", by: [
      DEFINE, "RSpec::Matchers::DSL::Matcher#initialize",
      "RSpec::Support::WithKeywordsWhenNeeded#class_exec",
      "RSpec::Matchers::DSL::Matcher#actual_arg_for",
      "RSpec::Matchers::DSL::Macros#match", "RSpec::Matchers::DSL::Macros#failure_message",
      "RSpec::Matchers::DSL::Macros#define_user_override"
    ]
    answers "RSpec::Matchers#%{accessor}", TYPE, by: [DEFINE], answered_by: DEFINE, expands: "custom_matchers"
    answers "RSpec::Matchers#%{accessor}", TYPE, by: [NEGATE, "RSpec::Matchers.alias_matcher", "RSpec::Matchers::DSL#alias_matcher"], answered_by: NEGATE, expands: "negated_matchers"

    # Lean decides what the conformance saw against the model of the
    # blocks' selves and the negation.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      lean.decide "agrees", *%w[positive negative receivers].map { (seen.fetch(_1) == true).to_s },
        about: "The defined matcher matched, the negated one matched another value, and the blocks ran on the matcher."
    end

    def self.write(page)
      page.observed(positive: true, negative: true, receivers: true)
    end
  end
end

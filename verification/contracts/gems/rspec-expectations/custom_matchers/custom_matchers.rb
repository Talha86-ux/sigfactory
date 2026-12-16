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
        "RSpec::Matchers::DSL#define_negated_matcher: alias_matcher(negated_name, base_name, :klass => AliasedNegatedMatcher, &description_override)",
        "RSpec::Matchers::DSL#alias_matcher: define_method(new_name) do |*args, &block|"
      ]
    observed_by "custom_matchers_conformance"
    at_run_time "the name passed to the DSL", free: "the checked file gives the literal name and no computed name is declared"
    assumes "the spec loads its matcher declarations before using them and does not replace RSpec::Matchers or the DSL"

    TYPE = "(*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped"
    DEFINE = "RSpec::Matchers::DSL#define"
    NEGATE = "RSpec::Matchers::DSL#define_negated_matcher"
    answers "RSpec::Matchers#%{accessor}", TYPE, by: [DEFINE], answered_by: DEFINE, expands: "custom_matchers"
    answers "RSpec::Matchers#%{accessor}", TYPE, by: [NEGATE, "RSpec::Matchers.alias_matcher", "RSpec::Matchers::DSL#alias_matcher"], answered_by: NEGATE, expands: "negated_matchers"

    def self.write(page)
      page.observed(positive: true, negative: true)
    end
  end
end

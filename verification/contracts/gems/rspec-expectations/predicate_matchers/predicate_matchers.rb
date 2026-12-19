# frozen_string_literal: true

# The contract of RSpec's dynamic predicate matchers. RSpec::Matchers
# answers each name it does not define in method_missing: a name of the
# form be_<x>, be_a_<x>, or be_an_<x> makes a matcher that calls <x>? (or
# <x>s?) on the value, a name of the form have_<x> one that calls
# has_<x>?, and any other name goes to super. So the gem declares, on
# RSpec::Matchers, each name of those forms that a checked file calls
# with no receiver, no def holds, and whose predicate some class or module
# holds. The matcher is untyped: a module ahead of RSpec::Matchers in a
# group, such as another library's matchers, can answer the same name with
# a def of its own. README.md beside this file says what it stands on.
#
# Boundary: this file reads what the conformance saw on the shop, and
# writes no signature of its own: the gem ships the type, and reads the
# names from the checked files. It loads no gem;
# predicate_matchers_conformance.rb loads the shop's rspec-expectations.

require_relative "../../../contract"

module Contracts
  class PredicateMatchers < Contract
    about "RSpec's dynamic predicate matchers: each be_<x>, be_a_<x>, be_an_<x>, and have_<x> that RSpec::Matchers answers in method_missing, " \
          "where no def holds the name and some class or module holds the predicate it calls."

    stands_on "rspec-expectations",
      "lib/rspec/matchers.rb" => [
        "RSpec::Matchers#method_missing: when BE_PREDICATE_REGEX",
        "RSpec::Matchers#method_missing: BuiltIn::BePredicate.new(method, *args, &block)",
        "RSpec::Matchers#method_missing: when HAS_REGEX",
        "RSpec::Matchers#method_missing: BuiltIn::Has.new(method, *args, &block)"
      ]

    at_run_time "the modules a group includes ahead of RSpec::Matchers", free: "a def of the same name answers first and may return another object; the gem's type of the name is untyped, " \
      "and the gem declares no name that a def it reads holds"
    at_run_time "the value the matcher is given", free: "the matcher calls the predicate only when it matches; a value without the predicate fails the expectation, which the type does not say"
    observed_by "predicate_matchers_conformance"
    assumes "no code of the app defines method_missing on RSpec::Matchers or on a module a group includes; " \
            "a name is declared only where no class or module the gem reads holds a def of it, and some class or module holds its predicate"

    # Any arguments and a block go to the predicate, and the matcher is
    # untyped, since a def ahead of method_missing may answer the name.
    MATCHER = "(*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped"
    MISSING = "RSpec::Matchers#method_missing"

    answers "RSpec::Matchers#%{accessor}", MATCHER, by: [MISSING], answered_by: MISSING, expands: "predicate_matchers"

    # What the conformance must see in the shop alone: the matcher class of
    # each form, and that another name is refused.
    SEEN = {
      "matchers" => {
        "be_x" => "RSpec::Matchers::BuiltIn::BePredicate", "be_a_x" => "RSpec::Matchers::BuiltIn::BePredicate",
        "be_an_x" => "RSpec::Matchers::BuiltIn::BePredicate", "have_x" => "RSpec::Matchers::BuiltIn::Has", "other" => "NoMethodError"
      },
      "predicates" => { "be_x" => true, "be_a_x" => true, "be_an_x" => true, "have_x" => true },
      "responds" => { "be_x" => true, "have_x" => true, "other" => false }
    }.freeze

    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
    end

    # The forms and what method_missing made, as Lean names them.
    FORMS = { "be_x" => ".beX", "be_a_x" => ".beAX", "be_an_x" => ".beAnX", "have_x" => ".haveX", "other" => ".other" }.freeze
    MADE = { "RSpec::Matchers::BuiltIn::BePredicate" => ".bePredicate", "RSpec::Matchers::BuiltIn::Has" => ".has",
             "NoMethodError" => ".noMethod" }.freeze

    # Lean decides what each form made, whether its matcher matched, and
    # whether the object responds to it, against the model of
    # method_missing. A class the model does not hold is decoded as a
    # BePredicate for the plain other name, which Lean refuses.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      rows = seen.fetch("matchers").map do |form, made|
        option = ->(value) { value.nil? ? "none" : "(some #{value == true})" }
        lean.tuple(FORMS.fetch(form), MADE.fetch(made, form == "other" ? ".bePredicate" : ".noMethod"),
          option.(seen.fetch("predicates")[form]), option.(seen.fetch("responds")[form]))
      end
      lean.decide "agrees", lean.list(rows), about: "Each be_ name made a BePredicate, each have_ name a Has, and another name raised."
    end

    def self.examples(probe, _report)
      probe.with(ruby: "", rbs: "module RSpec\n  module Matchers\n    def be_paid: #{MATCHER}\n  end\nend\n")
      probe.accepts "matchers.be_paid", matchers: "::RSpec::Matchers", as: "untyped"
      probe.accepts "matchers.be_paid(1, strict: true) { |value| value }", matchers: "::RSpec::Matchers", as: "untyped"
      # A name the gem did not declare stays refused.
      probe.refuses "matchers.be_paied", matchers: "::RSpec::Matchers", because: "Ruby::NoMethod"
    end
  end
end

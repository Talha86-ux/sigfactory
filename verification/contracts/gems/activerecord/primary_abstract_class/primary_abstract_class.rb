# frozen_string_literal: true

# The contract of primary_abstract_class: the class method that an
# application's abstract root class calls gives its receiver, so
# `ApplicationRecord.primary_abstract_class` keeps the type of the class
# it is called on. README.md beside this file says what it stands on.
#
# Boundary: this file reads the signatures of the model query stage and
# adds one member to them. It loads no gem of the application;
# primary_abstract_class_conformance.rb does.

require_relative "../../../contract"
# Where a member goes at the header of a class the stage declared.
require_relative "../../../../queries/portable_model_queries"

module Contracts
  class PrimaryAbstractClass < Contract
    about "ActiveRecord::Base.primary_abstract_class takes no argument and gives its receiver."
    # The member goes at the header of the class that the model query
    # stage declared, before the members of the models.
    after "through_collections"

    stands_on "activerecord",
      "lib/active_record/inheritance.rb" => ["def primary_abstract_class", "self.abstract_class = true",
        "ActiveRecord.application_record_class = self",
        "if ActiveRecord.application_record_class && ActiveRecord.application_record_class.name != name"]
    # The Lean model takes the registered class and the receiver.
    at_run_time "the class that ActiveRecord.application_record_class holds", :argument
    # It registers a class of its own, says it again, and lets another
    # class be refused.
    observed_by "primary_abstract_class_conformance"
    assumes "ordinary schema decoding, association scopes and model construction",
      "no custom method dispatch or later overrides"

    MEMBER = "  def self.primary_abstract_class: () -> self\n"

    # The conformance stops the run where a fact is not so, so each is
    # written for true.
    def self.write(page)
      page.observed(same_class: true, abstract: true, registered: true, repeat: true, conflict_preserved: true)
      page.stop("the model queries declared no ActiveRecord::Base") unless page.text.include?("class ::ActiveRecord::Base\n")
      page.rewrite { PortableModelQueries.add_methods(_1.dup, "class ::ActiveRecord::Base", MEMBER) }
      page.note(declared: MEMBER.strip)
    end

    # The call gives the class it is called on, and takes no argument.
    def self.examples(probe, _report)
      base = "singleton(::ActiveRecord::Base)"
      probe.accepts "record.primary_abstract_class", record: base, as: base
      probe.refuses "record.primary_abstract_class", record: base, as: "::Integer"
      probe.refuses "record.primary_abstract_class(:extra)", record: base, as: base, because: "Ruby::UnexpectedPositionalArgument"
    end

    # The member is the one written, and Lean proves that the first
    # registration keeps the application's root and another class is
    # refused while it stays.
    def self.certify(lean, _report, signatures)
      written = signatures.overloads("::ActiveRecord::Base", "primary_abstract_class", kind: :singleton)
      raise "ActiveRecord::Base.primary_abstract_class is written as #{written.inspect}" unless written == ["() -> self"]
      lean.state 'registerPrimary none "ApplicationRecord" = .ok "ApplicationRecord"', by: "rfl",
        about: "the first registration keeps the receiver"
      lean.state 'registerPrimary (some "ApplicationRecord") "OtherRecord" = .error "ApplicationRecord"',
        by: "primary_registration_preserves_conflict _ _ (by decide)", about: "another class is refused while the first stays"
    end
  end
end

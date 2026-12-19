# frozen_string_literal: true

# The contract of model class methods called on a relation: a relation
# answers the model's public class methods, run scoped to it, unless a
# relation method of that name answers first. Each gets an untyped
# member on the relation. README.md beside this file says what it stands
# on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads each model's class body and the reserved
# relation method names that the conformance hands over. It loads no
# gem; relation_class_methods_conformance.rb runs a class method on a
# relation on the bundle's own Active Record.

require_relative "../../../contract"
require "readers/schema"

module Contracts
  class RelationClassMethods < Contract
    about "A model's public class methods called on its relation, run scoped to that relation: untyped members on the relation unless the relation answers the name first."
    # It puts members on each model's relation sheet when the members come.
    after "model_members"

    # A relation and a collection proxy answer the class method through a
    # method that runs it inside scoping and gives what it gives, so the
    # copy on the relation has the class method's own result type.
    stands_on "activerecord",
      "lib/active_record/relation.rb" => [
        "_scoping(nil, registry) { instance_exec(...) || self }",
        "ActiveRecord::Relation#scoping: _scoping(self, registry, all_queries, &block)",
        "ActiveRecord::Relation#_scoping: yield"
      ],
      "lib/active_record/relation/delegation.rb" => [
        "ActiveRecord::Delegation::GeneratedRelationMethods#generate_method: scoping { model.\#{method}(...) }",
        "ActiveRecord::Delegation::GeneratedRelationMethods#generate_method: scoping { model.public_send(method, *args, **kwargs, &block) }",
        "ActiveRecord::Delegation::ClassSpecificRelation#method_missing: scoping { model.public_send(method, ...) }"
      ]
    at_run_time "model.scope_registry",
      assumed: "Active Record scopes the relation's class method call through its own scope registry without overriding _scoping"
    # It runs a public class method on a relation on a table of its own,
    # and hands over the names that ActiveRecord::Relation and
    # CollectionProxy already answer.
    observed_by "relation_class_methods_conformance"
# The copy on a relation runs the class method of the same name and gives
# what it gives, so the gem marks the copy as forwarding to it, and a
# rename tool renames the two as one method.
BY = %w[
  ActiveRecord::Delegation::ClassSpecificRelation#method_missing
  ActiveRecord::Delegation::GeneratedRelationMethods#generate_method
  ActiveRecord::Relation#scoping
  ActiveRecord::Relation#_scoping
].freeze
forwards BY.first, by: BY
    assumes "Ordinary Active Record relation scoping and class method forwarding",
      "Public class methods declared in the model's own class body"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      reserved = page.observed(class_method: true).fetch("reserved_relation_methods")
      rows = sheets.filter_map do |sheet|
        delegated = methods_of(sheet, reserved)
        sheet.member(:class_methods, delegated.map { "  def #{_1}: (*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped\n" }.join, on: %i[relation])
        { name: sheet.name, methods: delegated } if delegated.any?
      end
      page.note(models: rows)
    end

    # RelationClassMethods.lean holds the members the run wrote on each
    # relation to the model of dispatch: none is a name the relation
    # answers itself, which keeps its own method, and a class method ran
    # in the scoping of a relation.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      flag = seen.fetch("class_method") == true ? "true" : "false"
      reserved = lean.list(seen.fetch("reserved_relation_methods").map { lean.string(_1) })
      members = lean.list(report.fetch("models", []).map { |row| lean.list(row.fetch("methods").map { lean.string(_1) }) })
      lean.decide "agrees", flag, reserved, members,
        about: "Each member written on a relation forwards a class method whose name the relation does not answer itself."
    end

    class << self
      def methods_of(sheet, reserved)
        hidden = sheet.calls.select { _1.name == :private_class_method }
          .flat_map { _1.arguments&.arguments || [] }.filter_map { Schema.literal(_1) }
        sheet.defs.select { _1.receiver.is_a?(Prism::SelfNode) }.map { _1.name.to_s }.uniq
          .select { _1.match?(/\A[a-z_]\w*[?!]?\z/) } - reserved - hidden - %w[new]
      end
    end
  end
end

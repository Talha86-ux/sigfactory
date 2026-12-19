# A has_many's relations, and a model's relations under its scoping, are
# the model's AssociationRelation, which does not descend from its
# Relation; unscoped leaves the association. Each value is the class a run
# of Active Record 8.1 showed, with its ancestors (Instance in bin/probe).
# a3 reads in_batches under scoping with one order in the table.
# [name, nil, run-time value, target]
RELATION = %w[
    Order::ActiveRecord_Relation
    Order::GeneratedRelationMethods
    ActiveRecord::Base::GeneratedRelationMethods
    ActiveRecord::Delegation::ClassSpecificRelation
    ActiveRecord::Relation
    ActiveRecord::SignedId::RelationMethods
    ActiveRecord::TokenFor::RelationMethods
    ActiveRecord::FinderMethods
    ActiveRecord::Calculations
    ActiveRecord::SpawnMethods
    ActiveRecord::QueryMethods
    ActiveModel::ForbiddenAttributesProtection
    ActiveRecord::Batches
    ActiveRecord::Explain
    ActiveRecord::Delegation
    Enumerable
    ActiveSupport::Dependencies::RequireDependency
    Object
    ActiveSupport::ToJsonWithActiveSupportEncoder
    JSON::GeneratorMethods
    ActiveSupport::Tryable
    Kernel
    BasicObject
].freeze
ASSOCIATION_RELATION = %w[
    Order::ActiveRecord_AssociationRelation
    Order::GeneratedRelationMethods
    ActiveRecord::Base::GeneratedRelationMethods
    ActiveRecord::Delegation::ClassSpecificRelation
    ActiveRecord::AssociationRelation
    ActiveRecord::Relation
    ActiveRecord::SignedId::RelationMethods
    ActiveRecord::TokenFor::RelationMethods
    ActiveRecord::FinderMethods
    ActiveRecord::Calculations
    ActiveRecord::SpawnMethods
    ActiveRecord::QueryMethods
    ActiveModel::ForbiddenAttributesProtection
    ActiveRecord::Batches
    ActiveRecord::Explain
    ActiveRecord::Delegation
    Enumerable
    ActiveSupport::Dependencies::RequireDependency
    Object
    ActiveSupport::ToJsonWithActiveSupportEncoder
    JSON::GeneratorMethods
    ActiveSupport::Tryable
    Kernel
    BasicObject
].freeze
SHOP = {
  "insert" => [
    ["app/models/customer.rb", "  normalizes :email", <<~RUBY.gsub(/^(?=.)/, "  ")]
      def a0 = orders.placed
      def a1 = orders.where(status: "paid")
      def a2 = orders.scoping { Order.placed }
      def a3 = orders.scoping { Order.in_batches(of: 1).first }
      def a4 = orders.unscoped
      def a5 = Order.placed
      def a6 = orders.scoping { Order.where(status: "paid") }
      def a7 = orders.placed.newest_first
      def a8 = orders.scoping { Order.all }

    RUBY
  ]
}.freeze
association = "Instance[#{ASSOCIATION_RELATION.inspect}]"
relation = "Instance[#{RELATION.inspect}]"
CASES = [
  ["a0 scope on the association", nil, association, "Customer#a0"],
  ["a1 where on the association", nil, association, "Customer#a1"],
  ["a2 scope under scoping", nil, association, "Customer#a2"],
  ["a3 in_batches under scoping", nil, association, "Customer#a3"],
  ["a4 unscoped on the association", nil, relation, "Customer#a4"],
  ["a5 scope on the model, control", nil, relation, "Customer#a5"],
  ["a6 where under scoping", nil, association, "Customer#a6"],
  ["a7 scope extension on the association", nil, association, "Customer#a7"],
  ["a8 all under scoping", nil, association, "Customer#a8"]
].freeze

# frozen_string_literal: true

require "json"
require "rbs"
require "rbs/test"
require_relative "projection_conformance"
require_relative "branch_returns"

module BranchConformance
  def self.expected(tree, choices)
    return tree.fetch(:result) if tree.key?(:result)

    chosen = choices.fetch(tree.slice(:argument, :variable))
    expected(tree.fetch(chosen ? :yes : :no), choices)
  end

  def self.verify(key, evidence, scopes)
    method, node = ProjectionConformance.resolve(key, evidence, scopes)
    args = evidence.fetch("formals", [])
    raise "Unexpected branching parameters" unless method.parameters == args.map { [:req, _1.to_sym] }
    tree = BranchReturns.find(node, args)
    raise "Changed branch tree" unless tree && JSON.parse(JSON.generate(tree)) == evidence.fetch("branches")
    conditions = BranchReturns.conditions(tree).uniq
    variables = conditions.any? { _1.key?(:variable) }
    return { key:, cases: 0, reason: "class variable guard" } if key[3] && variables
    return { key:, cases: 0, reason: "too many guards for exhaustive conformance" } if conditions.size > 6

    checker = RBS::Test::TypeCheck.new(self_class: Object, builder: RBS::DefinitionBuilder.new(env: RBS::Environment.new),
                                      sample_size: 1, unchecked_classes: [])
    types = BranchReturns.types(tree).uniq.to_h do |name|
      [name, RBS::Parser.parse_signature("type result = #{name}").last.first.type]
    end
    masks = [false, true].repeated_permutation(conditions.size)
    cases = 0
    begin
      masks.each do |values|
        choices = conditions.zip(values).to_h
        receiver = ProjectionConformance.receiver(key, scopes, method.owner)
        arguments = Array.new(args.size)
        choices.each do |condition, value|
          if condition.key?(:variable)
            Object.instance_method(:instance_variable_set).bind_call(receiver, condition.fetch(:variable), value)
          else
            arguments[condition.fetch(:argument)] = value
          end
        end
        actual = method.bind_call(receiver, *arguments)
        wanted = types.fetch(expected(tree, choices))
        raise "Unexpected branch result #{key}" unless checker.value(actual, wanted)
        cases += 1
      end
    rescue TypeError => error
      return { key:, cases: 0, reason: error.class.name }
    end
    { key:, cases: }
  end
end

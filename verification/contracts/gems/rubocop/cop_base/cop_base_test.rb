# frozen_string_literal: true

# Exercise both sides of the boundary in a shop. The contract supplies
# the parent and the skeleton reader supplies only the child's own method.

require "minitest/autorun"
require "hegel"
require_relative "../../../contract_case"
require_relative "../../../../pipeline/chain"
require_relative "cop_base"

class CopBaseTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  PARAMETERS = %w[req key:message key:severity block].freeze

  def shop(parameters: PARAMETERS, inherited: true)
    written("cop_base", text: "", sources: {}, seen: { inherited:, parameters: })
  end

  def test_only_the_shop_cop_has_both_methods
    text, report = shop
    files = { "lib/shop/rule.rb" => <<~RUBY }
      module Shop
        class Rule < RuboCop::Cop::Base
          def check(node)
            add_offense(label(node))
          end
          def label(node) = node
        end
      end
      Object.new.label(nil)
      Object.new.add_offense(nil)
    RUBY
    full, = Pipeline::Skeletons.render(files, text, report.fetch(:verified_bases))
    assert_includes full, "class ::Shop::Rule < ::RuboCop::Cop::Base"
    errors = Pipeline::Chain.measure(files, full).fetch(:diagnostics)
    assert_equal [9, 10], errors.map { _1[:line] }.sort, errors.inspect
    assert errors.all? { _1[:id] == "Ruby::NoMethod" && _1[:message].include?("::Object") }
    assert_equal 1, Contracts::CopBase.probe(text, report)
  end

  def test_each_parameter_matters
    refute shop(inherited: false).last[:written]
    Hegel.test(test_cases: 12, database: nil) do |tc|
      parameters = PARAMETERS.dup
      parameters.delete_at(tc.draw(integers(min_value: 0, max_value: 3)))
      refute shop(parameters:).last[:written]
    end
  end

  def test_certificate_needs_the_method_and_the_parent
    text, report = shop
    assert_certificate(
      no_keyword: [text.sub(", ?message: untyped", "")],
      wrong_parent: [text, report.merge(verified_bases: ["Object"])]
    ) do |signature = text, evidence = report|
      certified("cop_base", report: evidence, signatures: signature)
    end
  end
end

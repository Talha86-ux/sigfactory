# frozen_string_literal: true

# Only a callback whose runner is known may change self. Check the
# declarations, the scope of each note and the calls in an invented shop.

require "minitest/autorun"
require "hegel"
require_relative "../../../contract_case"
require_relative "../../../../pipeline/chain"
require_relative "action_callbacks"

class ActionCallbacksTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  PATH = "app/controllers/orders_controller.rb"
  BASE = <<~RBS
    module ::ActionController
    end
    class ::ActionController::Base
      def self.caches_page: (*untyped) -> untyped
    end
    class ::OrdersController < ::ActionController::Base
      def self.caches_page: (*untyped) -> untyped
      def params: () -> untyped
      def label: () -> ::String
    end
  RBS
  SOURCE = <<~RUBY
    class OrdersController < ActionController::Base
      def self.caches_page(*actions)
        super(*actions, if: proc { label && missing_tag })
      end
      before_action { label && missing_tag }
      proc { label }
      caches_page :show, if: -> { label }
    end
  RUBY

  def shop(source = SOURCE, cache: true)
    files = { PATH => source }
    controllers = Controllers.of(files)
    report = { contracts: { strong_parameters: { written: true, controllers: },
                            page_caching: { written: cache, observations: { "condition" => cache } } } }
    written("action_callbacks", text: BASE, files:, checked: files, sources: {}, report:, seen: { before: true })
  end

  def test_only_the_forwarded_condition_and_the_before_action_run_on_an_instance
    text, report = shop
    assert report[:written]
    files = Contracts.annotated({ PATH => SOURCE }, report.fetch(:annotations))
    errors = Pipeline::Chain.measure(files, text).fetch(:diagnostics)
    assert_equal [3, 5, 6, 7], errors.map { _1[:line] }.sort
    errors.each do |error|
      assert_equal "Ruby::NoMethod", error[:id]
      expected = error[:line] < 6 ? "Type `::OrdersController` does not have method `missing_tag`" :
        "Type `singleton(::OrdersController)` does not have method `label`"
      assert_equal expected, error[:message]
    end
    assert_equal 1, Contracts::ActionCallbacks.probe(text, report)
  end

  def test_the_note_needs_the_cache_and_no_other_use_of_self
    refute shop(cache: false).last.key?(:annotations)
    ["label; super(*actions,", "super(label,", "super(*actions, only: :show,"].each do |change|
      source = SOURCE.sub("super(*actions,", change)
      refute shop(source).last.key?(:annotations)
    end
    refute shop(SOURCE.sub("if: proc", "unless: proc")).last.key?(:annotations)
    refute shop(SOURCE.sub("proc {", "other.proc {")).last.key?(:annotations)
    refute shop(SOURCE.sub(" })", " }) # keep")).last.key?(:annotations)
  end

  def test_only_the_rest_parameter_can_be_forwarded
    Hegel.test(test_cases: 40, database: nil) do |tc|
      original = tc.draw(integers(min_value: 1, max_value: 8))
      forwarded = tc.draw(integers(min_value: 1, max_value: 8))
      text = SOURCE.sub("*actions", "*items#{original}").sub("*actions", "*items#{forwarded}")
      node = Prism.parse(text).value.statements.body.first.body.body.first
      assert_equal original == forwarded, !!Contracts::ActionCallbacks.condition(node)
    end
  end

  def test_the_certificate_needs_both_receivers
    text, report = shop
    assert_certificate(
      wrong_self: [text.sub("[self: instance]", "[self: singleton(::OrdersController)]")],
      no_note: [text, report.merge(annotations: [])],
      wrong_line: [text, report.merge(annotations: [report[:annotations].first.merge(line: 6)])],
      no_condition: [text, report.merge(condition: false)]
    ) do |signature = text, evidence = report|
      certified("action_callbacks", report: evidence, signatures: signature)
    end
  end
end

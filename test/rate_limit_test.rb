# frozen_string_literal: true

require "test_helper"

# Plain Steep on the lambdas of rate_limit, protect_from_forgery, and
# content_security_policy: Rails runs them on the controller that takes the
# request, so a call in one is checked on it. The shop has no controller,
# so the facts are those of the shop with an RBS collection and two
# controllers added, on the controller class the Rails signatures declare.
class RateLimitTest < Minitest::Test
  CONTROLLERS = [
    Sigfactory::Facts::Namespace.new(
      name: "ApplicationController", kind: "class", superclass: "ActionController::Base", includes: [], extends: [], self_type: nil,
      constants: [], defined_methods: [], record: nil, url_helpers: nil, generated_methods: [], mailer_prefixes: [], mailer_actions: [], prepends: [], gem_methods: []
    ),
    Sigfactory::Facts::Namespace.new(
      name: "OrdersController", kind: "class", superclass: "ApplicationController", includes: [], extends: [], self_type: nil, constants: [],
      defined_methods: [Sigfactory::Facts::Method.new(name: "too_many", singleton: false, visibility: "private", parameters: [])],
      record: nil, url_helpers: nil, generated_methods: [], mailer_prefixes: [], mailer_actions: [], prepends: [], gem_methods: []
    )
  ].freeze

  def test_a_lambda_of_rate_limit_runs_on_the_controller
    facts = Shop::Collection.facts.with(namespaces: (Shop::Collection.facts.namespaces + CONTROLLERS).sort_by(&:name))
    ruby = <<~RUBY
      class ApplicationController < ActionController::Base
      end

      class OrdersController < ApplicationController
        rate_limit to: 3, within: 60, by: -> { too_many }, with: -> { too_many.to_s }
        rate_limit to: 3, within: 60, with: -> { too_mny }
        rate_limit to: 3, within: 60, with: :too_many

        private

        def too_many = nil
      end
    RUBY
    assert_equal ["app/probe.rb:6:43: [error] Type `::OrdersController` does not have method `too_mny`"],
                 Probe.check(ruby, facts: facts, collection: true).map(&:to_s)
  end

  # Rails runs allow_browser's if: and unless: as a before_action's, and
  # each etag block with instance_exec, on the controller.
  def test_allow_browser_and_etag_run_on_the_controller
    facts = Shop::Collection.facts.with(namespaces: (Shop::Collection.facts.namespaces + CONTROLLERS).sort_by(&:name))
    ruby = <<~RUBY
      class ApplicationController < ActionController::Base
      end

      class OrdersController < ApplicationController
        allow_browser versions: :modern, if: -> { too_many }
        allow_browser versions: :modern, unless: -> { too_mny }
        allow_browser versions: :modern, block: -> { too_many }
        etag { too_many }
        etag { |options| too_mny }

        private

        def too_many = nil
      end
    RUBY
    assert_equal ["app/probe.rb:6:48: [error] Type `::OrdersController` does not have method `too_mny`",
                  "app/probe.rb:9:19: [error] Type `::OrdersController` does not have method `too_mny`"],
                 Probe.check(ruby, facts: facts, collection: true).map(&:to_s)
  end

  # A concern of one controller runs its included block on it, so the
  # lambdas there reach the controller's private methods too.
  def test_the_lambdas_of_protect_from_forgery_and_content_security_policy_run_on_the_controller
    concern = Sigfactory::Facts::Namespace.new(
      name: "Guarded", kind: "module", superclass: nil, includes: [], extends: ["ActiveSupport::Concern"], self_type: "ActionController::Base",
      constants: [], defined_methods: [Sigfactory::Facts::Method.new(name: "api?", singleton: false, visibility: "private", parameters: [])],
      record: nil, url_helpers: nil, generated_methods: [], mailer_prefixes: [], mailer_actions: [], prepends: [], gem_methods: []
    )
    controllers = CONTROLLERS.map { _1.name == "OrdersController" ? _1.with(includes: ["Guarded"]) : _1 }
    facts = Shop::Collection.facts.with(namespaces: (Shop::Collection.facts.namespaces + controllers + [concern]).sort_by(&:name))
    ruby = <<~RUBY
      module Guarded
        extend ActiveSupport::Concern

        included do
          protect_from_forgery with: :exception, unless: -> { api? }
          protect_from_forgery with: :exception, if: -> { ap? }
          content_security_policy if: -> { too_many } do |policy|
            policy.to_s
          end
        end

        private

        def api? = false
      end
    RUBY
    assert_equal ["app/probe.rb:6:52: [error] Type `::OrdersController` does not have method `ap?`"],
                 Probe.check(ruby, facts: facts, outlined: true, collection: true).map(&:to_s)
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_route_plan"

class PortableRoutePlanTest < Minitest::Test
  def test_extracts_only_literal_route_data
    rows = PortableRoutePlan.scan(<<~RUBY)
      Rails.application.routes.draw do
        root "parcels#index"
        get "ready" => "parcels#ready", as: :ready
        resources :parcels, path: "packages", only: [:show, :create] do
          member do
            post :close
          end
          resource :label, only: :show
        end
      end
    RUBY
    assert_equal [:root, :get, :resources], rows.map { _1.fetch(:operation) }
    resource = rows.last
    assert_equal({ "path" => "packages", "only" => ["show", "create"] }, resource.fetch(:options))
    member, label = resource.fetch(:nested)
    assert_equal "close", member.fetch(:nested).fetch(0).fetch(:name)
    assert_equal ["label", { "only" => ["show"] }], label.values_at(:name, :options)
  end

  def test_leaves_dynamic_or_unsupported_draws_unresolved
    [
      'root ENV.fetch("LANDING")',
      'resources :parcels, only: allowed_actions',
      'resources :parcels, only: :show do; mount engine; end',
      'resources :people, only: :show',
      'resources :parcels, only: :show do; resource :label, only: :index; end',
      'get "ready" => "parcels#ready", as: :ready, constraints: custom',
      'root "parcels#index"; instance_eval(payload)'
    ].each do |body|
      assert_nil PortableRoutePlan.scan("Rails.application.routes.draw do; #{body}; end"), body
    end
  end
  def test_keeps_the_body_of_a_draw_on_a_named_application
    source = <<~RUBY
      require "sidekiq/web"

      Shop::Application.routes.draw do
        devise_for :users
        root to: "pages#index"
      end
    RUBY
    assert_nil PortableRoutePlan.scan(source)
    body = PortableRoutePlan.body(source)
    assert_equal ["sidekiq/web"], body.fetch(:requires)
    assert_equal "Shop::Application", body.fetch(:application)
    assert_equal 4, body.fetch(:line)
    assert_nil PortableRoutePlan.body("Rails.application.routes.draw do\n  root to: \"a#b\"\nend\n")[:application]
  end

  def test_refuses_other_statements_before_the_draw
    [
      "require ENV.fetch(\"ENGINE\")\nRails.application.routes.draw do\n  root \"a#b\"\nend\n",
      "load \"engine.rb\"\nRails.application.routes.draw do\n  root \"a#b\"\nend\n",
      "Other.routes.draw do\n  root \"a#b\"\nend\n"
    ].each { assert_nil PortableRoutePlan.body(_1), _1 }
  end
end

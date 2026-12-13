# frozen_string_literal: true

require "minitest/autorun"
require "rbs"
require_relative "portable_devise"

class PortableDeviseTest < Minitest::Test
  ROUTES = <<~RUBY
    CodeTriage::Application.routes.draw do
      devise_for :users, skip: [:registration],
        controllers: {omniauth_callbacks: "users/omniauth_callbacks"}
      namespace :admin do
        devise_for :accounts
      end
      if false
        devise_for :people
      end
    end
  RUBY

  def test_literal_devise_for_is_read_and_a_namespace_is_not
    assert_equal [{ "resource" => "users", "class_name" => nil, "singular" => nil }],
      PortableDevise.mappings(ROUTES)
    named = <<~RUBY
      Rails.application.routes.draw do
        devise_for :accounts, class_name: "Admin", singular: :manager
      end
    RUBY
    assert_equal [{ "resource" => "accounts", "class_name" => "Admin", "singular" => "manager" }],
      PortableDevise.mappings(named)
    assert_empty PortableDevise.mappings("devise_for users\n")
  end

  def test_includes_are_read_only_from_the_class_body
    helper = <<~RUBY
      class ActionDispatch::IntegrationTest
        include Warden::Test::Helpers
      end
    RUBY
    assert_equal [{ "name" => "ActionDispatch::IntegrationTest", "superclass" => nil }],
      PortableDevise.classes_including(helper, PortableDevise::WARDEN_HELPERS)
    nested = <<~RUBY
      class UsersControllerTest < ActionController::TestCase
        include Devise::Test::ControllerHelpers
      end
      class ActionController::TestCase
        def around
          include Devise::Test::ControllerHelpers
        end
      end
    RUBY
    assert_equal [{ "name" => "UsersControllerTest", "superclass" => "ActionController::TestCase" }],
      PortableDevise.classes_including(nested, PortableDevise::CONTROLLER_HELPERS)
  end

  def test_extension_types_the_mapping_and_the_test_helpers
    text = PortableDevise.extension(
      [{ "name" => "user", "model" => "User" }],
      [{ "name" => "ActionDispatch::IntegrationTest", "superclass" => nil }],
      [{ "name" => "UsersControllerTest", "superclass" => "ActionController::TestCase" }]
    )
    RBS::Parser.parse_signature(text)
    assert_includes text, "def current_user: () -> untyped"
    assert_includes text, "def user_signed_in?: () -> bool"
    assert_includes text, "def authenticate_user!: (?untyped) -> untyped"
    assert_includes text, "def sign_in: (untyped, ?scope: untyped) -> untyped"
    assert_includes text, "def login_as: (untyped, ?scope: untyped) -> untyped"
    assert_includes text, "class ::UsersControllerTest < ::ActionController::TestCase\n  include ::Devise::Test::ControllerHelpers\n"
    nested = PortableDevise.extension([], [], [{ "name" => "Users::OmniauthCallbacksControllerTest", "superclass" => "ActionController::TestCase" }])
    assert_includes nested, "module ::Users\nend\nclass ::Users::OmniauthCallbacksControllerTest < ::ActionController::TestCase\n"
    assert_equal [{ "name" => "UsersControllerTest", "superclass" => "ActionController::TestCase" }],
      PortableDevise.known("class ::UsersControllerTest < ::ActionController::TestCase\n", [
        { "name" => "UsersControllerTest", "superclass" => "ActionController::TestCase" },
        { "name" => "Users::OmniauthCallbacksControllerTest", "superclass" => "ActionController::TestCase" }
      ])
    certificate = PortableDevise.certificate(text, ["user"])
    assert_includes certificate, 'emitted "current_user" = .untyped'
    assert_includes certificate, 'emitted "user_signed_in?" = .bool'
    assert_includes certificate, 'emitted "authenticate_user!" = .untyped'
    assert_includes certificate, 'emitted "sign_in" = .untyped'
  end

  def test_a_lock_without_devise_adds_nothing
    text, report = PortableDevise.render("class ::ActionController::Base\nend\n", {}, "/tmp", "/tmp", "", "")
    assert_equal "class ::ActionController::Base\nend\n", text
    assert_equal "no locked Devise", report[:unresolved]
  end
end

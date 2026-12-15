# frozen_string_literal: true

# The made-up run that the tests of the Devise contract share: a routes
# file with one literal devise_for, test files that include each helper
# module, and what the module the contract was moved from wrote for it,
# byte for byte.

require_relative "devise"

module DeviseCase
  ROUTES = <<~ROUTES
    Rails.application.routes.draw do
      devise_for :users
      resources :parcels
    end
  ROUTES
  # The test classes that the stages before have declared. OtherTest is
  # not one of them, so the contract leaves it alone.
  BEFORE = "module ::ActionDispatch\nend\nclass ::ActionDispatch::IntegrationTest\nend\n" \
    "class ::StampsControllerTest < ::ActionController::TestCase\nend\n" \
    "class ::Parcels::LabelsControllerTest < ::ActionController::TestCase\nend\n"
  FILES = {
    "test/test_helper.rb" => "class ActionDispatch::IntegrationTest\n  include Warden::Test::Helpers\nend\n",
    "test/controllers/stamps_controller_test.rb" => "class StampsControllerTest < ActionController::TestCase\n  include Devise::Test::ControllerHelpers\nend\n",
    "test/controllers/parcels/labels_controller_test.rb" => "module Parcels\n  class LabelsControllerTest < ActionController::TestCase\n    include Devise::Test::ControllerHelpers\n  end\nend\n",
    "test/controllers/other_test.rb" => "class OtherTest < ActionController::TestCase\n  include Devise::Test::ControllerHelpers\nend\n",
    "app/models/user.rb" => "class User\nend\n"
  }.freeze
  MAPPING = {
    "resource" => "users", "class_name" => nil, "singular" => nil, "name" => "user", "model" => "User",
    "current" => "User", "missing" => "NilClass", "signed_in" => "TrueClass", "signed_out" => "FalseClass"
  }.freeze
  SEEN = { "mappings" => [MAPPING], "sign_in_without_resource" => "ArgumentError", "login_as_without_user" => "ArgumentError" }.freeze

  WRITTEN = <<~RBS
    module ::ActionDispatch
    end
    class ::ActionDispatch::IntegrationTest
    end
    class ::StampsControllerTest < ::ActionController::TestCase
    end
    class ::Parcels::LabelsControllerTest < ::ActionController::TestCase
    end
    module ::Devise
    end
    module ::Devise::Test
    end
    module ::Devise::Test::ControllerHelpers
      def sign_in: (untyped, ?scope: untyped) -> untyped
      def sign_out: (untyped) -> untyped
    end
    module ::Warden
    end
    module ::Warden::Test
    end
    module ::Warden::Test::Helpers
      def login_as: (untyped, ?scope: untyped) -> untyped
      def logout: (*untyped) -> untyped
    end
    module ::ActionController
    end
    module ::ActionDispatch
    end
    class ::ActionController::Base
    def current_user: () -> ::User?
    def user_signed_in?: () -> bool
    def authenticate_user!: (?untyped) -> untyped
    def user_session: () -> untyped
    end
    module ::ActionDispatch
    end
    class ::ActionDispatch::IntegrationTest
      include ::Warden::Test::Helpers
    end
    class ::StampsControllerTest < ::ActionController::TestCase
      include ::Devise::Test::ControllerHelpers
    end
    module ::Parcels
    end
    class ::Parcels::LabelsControllerTest < ::ActionController::TestCase
      include ::Devise::Test::ControllerHelpers
    end

  RBS
end

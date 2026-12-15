# frozen_string_literal: true

# What the contract writes when the booted application named a parent
# that the signatures before it declare as a controller, and that it
# writes nothing, or stops, otherwise.

require "minitest/autorun"
require_relative "../../../contract_case"

class DeviseControllersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = <<~RBS
    module ::ActionController
    end
    class ::ActionController::Base
    end
    class ::ParcelController < ::ActionController::Base
    end
  RBS
  SOURCES = { "app/controllers/devise_controller.rb" => { gem: "devise-0.0.0", sha256: "a" * 64 },
    "app/controllers/devise/omniauth_callbacks_controller.rb" => { gem: "devise-0.0.0", sha256: "b" * 64 },
    "lib/devise/rails.rb" => { gem: "devise-0.0.0", sha256: "c" * 64 },
    "lib/devise.rb" => { gem: "devise-0.0.0", sha256: "d" * 64 },
    "lib/devise/controllers/helpers.rb" => { gem: "devise-0.0.0", sha256: "e" * 64 } }.freeze
  SIGN_IN = { owner: "Devise::Controllers::Helpers", parameters: [%w[req resource_or_scope], %w[rest args]] }.freeze

  def seen(parent = "ParcelController", **more)
    { parent:, classes: { "DeviseController" => parent, "Devise::OmniauthCallbacksController" => "DeviseController" },
      helpers: true, sign_in_and_redirect: SIGN_IN }.merge(more)
  end

  def test_the_controllers_inherit_the_parent_the_application_named
    text, report = written("devise_controllers", text: BEFORE, sources: SOURCES, seen: seen)
    assert_equal BEFORE + <<~RBS, text
      module ::Devise
      end
      module ::Devise::Controllers
      end
      class ::DeviseController < ::ParcelController
      end
      class ::Devise::OmniauthCallbacksController < ::DeviseController
      end
      module ::Devise::Controllers::Helpers
        def sign_in_and_redirect: (untyped, *untyped, **untyped) -> untyped
      end
      class ::ActionController::Base
        include ::Devise::Controllers::Helpers
      end
    RBS
    assert report[:written]
    assert_equal({ "DeviseController" => "ParcelController", "Devise::OmniauthCallbacksController" => "DeviseController" },
      DeclaredSuperclasses.of(text).slice("DeviseController", "Devise::OmniauthCallbacksController"))
  end

  def test_a_parent_that_is_a_base_itself_is_taken
    text, = written("devise_controllers", text: BEFORE, sources: SOURCES, seen: seen("ActionController::Base"))
    assert_includes text, "class ::DeviseController < ::ActionController::Base\n"
  end

  def test_a_parent_the_signatures_do_not_declare_as_a_controller_writes_nothing
    text, report = written("devise_controllers", text: BEFORE + "class ::Parcel\nend\n", sources: SOURCES, seen: seen("Parcel"))
    assert_equal BEFORE + "class ::Parcel\nend\n", text
    assert_equal "the signatures before this contract declare no controller Parcel", report[:unresolved]
  end

  def test_a_class_the_signatures_declare_already_writes_nothing
    before = BEFORE + "class ::DeviseController < ::ParcelController\nend\n"
    _, report = written("devise_controllers", text: before, sources: SOURCES, seen: seen)
    assert_equal "the signatures before this contract declare DeviseController already", report[:unresolved]
  end

  def test_a_callbacks_controller_with_another_superclass_stops_the_contract
    classes = { "DeviseController" => "ParcelController", "Devise::OmniauthCallbacksController" => "ParcelController" }
    error = assert_raises(RuntimeError) { written("devise_controllers", text: BEFORE, sources: SOURCES, seen: seen(classes:)) }
    assert_includes error.message, "another value of classes"
  end

  def test_helpers_that_moved_stop_the_contract
    error = assert_raises(RuntimeError) do
      written("devise_controllers", text: BEFORE, sources: SOURCES, seen: seen(sign_in_and_redirect: SIGN_IN.merge(parameters: [%w[req resource]])))
    end
    assert_includes error.message, "another value of sign_in_and_redirect"
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("devise_controllers", text: BEFORE)
  end

  # The locked engine and class lines, as the reads in the head take them.
  def test_the_reads_of_the_locked_source
    contract = contract("devise_controllers").implementation
    engine = <<~RUBY
      module Devise
        class Engine < ::Rails::Engine
          initializer "devise.url_helpers" do
            Devise.include_helpers(Devise::Controllers)
          end
        end
      end
    RUBY
    assert contract.includes_controller_helpers?(engine)
    refute contract.includes_controller_helpers?(engine.sub("Devise.include_helpers", "Devise.include_helpers(x) if false\n    Devise.include_helpers"))
    refute contract.includes_controller_helpers?(engine.sub("class Engine", "class Other"))
  end
end

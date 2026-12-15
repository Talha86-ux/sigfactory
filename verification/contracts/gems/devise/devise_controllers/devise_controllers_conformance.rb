# frozen_string_literal: true

# Asks the booted application which controller Devise.parent_controller
# names, loads Devise's two controllers as the application loads them,
# and hands the contract the superclass each one has, whether
# ActionController::Base includes Devise::Controllers::Helpers, and where
# sign_in_and_redirect is defined, with its parameters. It reads and
# writes no database.

require_relative "../../../conformance"

Contracts::Conformance.run("devise_controllers", plan: :required) do |check|
  parent = Devise.parent_controller
  begin
    parent.constantize
  rescue NameError
    next check.saw(unresolved: "the application defines no #{parent}, which Devise.parent_controller names")
  end
  root = Gem.loaded_specs.fetch("devise").full_gem_path
  seen = check.observing do
    classes = [DeviseController, Devise::OmniauthCallbacksController].to_h { [_1.name, _1.superclass.name] }
    method = ActionController::Base.instance_method(:sign_in_and_redirect)
    check.holds("sign_in_and_redirect is the one of the locked helpers") do
      File.realpath(method.source_location.first) == File.realpath(File.join(root, "lib/devise/controllers/helpers.rb"))
    end
    { parent:, classes:, helpers: ActionController::Base.include?(Devise::Controllers::Helpers),
      sign_in_and_redirect: { owner: method.owner.name, parameters: method.parameters.map { |kind, name| [kind.to_s, name.to_s] } } }
  end
  check.holds("each Devise controller loads from the locked gem") do
    %w[app/controllers/devise_controller.rb app/controllers/devise/omniauth_callbacks_controller.rb].all? do |path|
      $LOADED_FEATURES.include?(File.realpath(File.join(root, path))) || $LOADED_FEATURES.include?(File.join(root, path))
    end
  end
  check.saw(**seen)
end

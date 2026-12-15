# frozen_string_literal: true

# The contract of Devise's controllers: DeviseController inherits the
# controller that Devise.parent_controller names, which the application
# sets, and Devise::OmniauthCallbacksController inherits DeviseController.
# So an application's controller that inherits one of them is a
# controller, and the stages after this one can follow its superclass
# through the signatures to ActionController::Base. Devise's engine also
# includes Devise::Controllers::Helpers in every controller, with
# sign_in_and_redirect. README.md beside this file says what it stands on.
#
# Boundary: this file reads the locked source, the signatures before it,
# and what the conformance saw in the booted application, and writes
# signatures. It loads no gem of the application;
# devise_controllers_conformance.rb does.
#
# Inside `module Contracts` the constant `Devise` is the contract of the
# Devise helpers, so the gem's own constants are written with a leading
# `::` or as strings.

require "prism"
require_relative "../../../contract"
require_relative "../../../class_body"
require_relative "../../../../application/controllers"

module Contracts
  class DeviseControllers < Contract
    about "Devise's controllers with the superclass the application sets, and sign_in_and_redirect on every controller."
    # The parent that the application sets is the application's own
    # controller, which strong_parameters declares first. The route
    # helpers go on that controller too, so a controller that inherits
    # Devise's has them.
    after "strong_parameters"

    OMNIAUTH = "Devise::OmniauthCallbacksController"
    HELPERS = "Devise::Controllers::Helpers"

    # The superclass of each class is written in its class line, which no
    # method holds: the tree says what the line names.
    stands_on "devise", { "app/controllers/devise_controller.rb" => [] } do |source|
      {} if ClassBody.superclass(source, "DeviseController") == "Devise.parent_controller.constantize"
    end
    stands_on "devise", { "app/controllers/devise/omniauth_callbacks_controller.rb" => [] } do |source|
      {} if ClassBody.superclass(source, OMNIAUTH) == "DeviseController"
    end
    stands_on "devise", { "lib/devise/rails.rb" => [] } do |source|
      {} if includes_controller_helpers?(source)
    end
    stands_on "devise", "lib/devise.rb" => ["def self.include_helpers(scope)", "ActiveSupport.on_load(:action_controller) do",
      "include scope::Helpers if defined?(scope::Helpers)"]
    stands_on "devise", "lib/devise/controllers/helpers.rb" => ["def sign_in_and_redirect(resource_or_scope, *args)",
      "redirect_to after_sign_in_path_for(resource)"]
    derives "that DeviseController inherits the class that Devise.parent_controller names, read from the locked class line",
      "that Devise::OmniauthCallbacksController inherits DeviseController, read from the locked class line",
      "that Devise's engine calls Devise.include_helpers(Devise::Controllers) in an initializer on no condition, read from the locked engine"
    # The Lean model takes the parent as the class the chain reaches.
    at_run_time "Devise.parent_controller", :argument
    at_run_time "defined?(Devise::Controllers::Helpers)",
      guarded: "the conformance sees ActionController::Base include Devise::Controllers::Helpers in the booted application"
    # It asks the booted application which parent it set, and sees each
    # class inherit what the contract writes.
    observed_by "devise_controllers_conformance", on: :application
    assumes "no file of the application defines DeviseController or Devise::OmniauthCallbacksController again",
      "Devise.parent_controller does not change after the application boots"

    # What the conformance must see of sign_in_and_redirect: where it is
    # defined, and its parameters as Ruby gives them.
    SIGN_IN = { "owner" => HELPERS, "parameters" => [%w[req resource_or_scope], %w[rest args]] }.freeze

    # Whether the engine's body holds an initializer whose block is the one
    # call `Devise.include_helpers(Devise::Controllers)`.
    def self.includes_controller_helpers?(source)
      body = ClassBody.find(source, "Devise::Engine")&.body
      return false unless body.is_a?(Prism::StatementsNode)
      body.body.any? do |node|
        next false unless node.is_a?(Prism::CallNode) && node.name == :initializer && !node.receiver && node.block
        statements = node.block.body
        statements.is_a?(Prism::StatementsNode) && statements.body.map(&:slice) == ["Devise.include_helpers(Devise::Controllers)"]
      end
    end

    def self.chain(parent) = { "DeviseController" => parent, OMNIAUTH => "DeviseController" }

    def self.write(page)
      parent = page.observed.fetch("parent")
      page.observed(classes: chain(parent), helpers: true, sign_in_and_redirect: SIGN_IN)
      page.stop("the parent controller #{parent} is no constant name") unless parent.match?(/\A[A-Z]\w*(?:::[A-Z]\w*)*\z/)
      declared = DeclaredSuperclasses.of(page.text)
      bases = Controllers::BASES
      # An application that names a parent the signatures do not know as a
      # controller would get a Devise controller that is none.
      unless bases.include?(parent) || DeclaredSuperclasses.reaches?(parent, bases, declared)
        page.stop("the signatures before this contract declare no controller #{parent}")
      end
      page.stop("the signatures before this contract declare no class ActionController::Base") unless declared.key?("ActionController::Base")
      again = chain(parent).keys.select { declared.key?(_1) }
      page.stop("the signatures before this contract declare #{again.join(' and ')} already") unless again.empty?
      modules = %w[Devise Devise::Controllers].reject { page.text.match?(/^\s*module ::#{Regexp.escape(_1)}$/) }
      page.add(<<~RBS)
        #{modules.map { "module ::#{_1}\nend\n" }.join}class ::DeviseController < ::#{parent}
        end
        class ::#{OMNIAUTH} < ::DeviseController
        end
        module ::#{HELPERS}
          def sign_in_and_redirect: (untyped, *untyped, **untyped) -> untyped
        end
        class ::ActionController::Base
          include ::#{HELPERS}
        end
      RBS
      page.note(parent:)
    end

    # A class that inherits the callbacks controller is a controller: it
    # reads params as strong_parameters writes them, and signs a record in
    # with the keywords that Devise's own callbacks pass.
    def self.examples(probe, _report)
      probe.inherits "::#{OMNIAUTH}"
      probe.accepts "params", as: "::ActionController::Parameters"
      probe.accepts "sign_in_and_redirect(Object.new, event: :authentication)", as: "untyped"
      probe.accepts "sign_in_and_redirect(:user, Object.new)", as: "untyped"
      probe.refuses "sign_in_and_redirect", as: "untyped", because: "Ruby::InsufficientPositionalArguments"
    end

    # Each written superclass, decoded to the class of the model it names,
    # against the superclass that Devise's source gives the class.
    def self.certify(lean, report, signatures)
      parent = report.fetch("observations").fetch("parent")
      kinds = { parent => "parent", "DeviseController" => "devise_controller", OMNIAUTH => "omniauth_callbacks" }
      written = chain(parent).keys.map do |name|
        lean.tuple(lean.tag(kinds.fetch(name)), lean.tag(kinds.fetch(signatures.superclass(name).to_s, "other")))
      end
      lean.decide "accepts", lean.list(written), about: "The superclasses of Devise's controllers as the RBS writes them."
    end
  end
end

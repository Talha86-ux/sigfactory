# frozen_string_literal: true

# Calls each kind of helper method through the view of a made-up
# controller on the booted application, and hands the contract whether
# the view's call gave the very object the controller's method gave.

require_relative "../../../conformance"

Contracts::Conformance.run("helper_methods", plan: :required) do |check|
  require "action_controller"

  # The values are objects of their own, so equal? says the helper
  # returned the controller's value and not a copy.
  base = Class.new(ActionController::Base) do
    def plain = (@plain ||= Object.new)
    def with_arguments(first, second = nil, key:) = [first, second, key]
    def with_block = yield(:given)
    def overridden = :base

    private

    def hidden = (@hidden ||= Object.new)
  end
  check.holds("helper_method writes a def of each name") do
    base.helper_method :plain, :with_arguments, :with_block, :hidden, :overridden
    %i[plain with_arguments with_block hidden overridden].all? { base._helpers.public_method_defined?(_1, false) }
  end
  child = Class.new(base) { def overridden = :child }
  # A controller with no name gets no constant, so the module is read
  # through the class attribute that the constant names in an app.
  same = check.observing do
    controller = child.new
    controller.set_request!(ActionDispatch::Request.new(Rack::MockRequest.env_for("/")))
    view = controller.view_context
    values = [:value]
    {
      "no argument" => view.plain.equal?(controller.plain),
      "positional and keyword arguments" => view.with_arguments(values, key: :k) == [values, nil, :k] && view.with_arguments(values, key: :k).first.equal?(values),
      "a block" => view.with_block { _1 } == :given,
      "a private method" => view.hidden.equal?(controller.send(:hidden)),
      "an override in a subclass" => view.overridden == :child
    }
  end
  check.holds("the module of a named controller is its HelperMethods constant") do
    named = Class.new(ActionController::Base)
    Object.const_set(:SigfactoryConformanceHelperController, named)
    named.helper_method :plain
    named.const_get(:HelperMethods, false).equal?(named._helpers)
  ensure
    Object.send(:remove_const, :SigfactoryConformanceHelperController) if Object.const_defined?(:SigfactoryConformanceHelperController, false)
  end
  check.holds("the def is written in the helper module, not on the controller") { child._helpers.instance_method(:plain).owner.equal?(base._helpers) }
  check.saw(same:)
end

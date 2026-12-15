# frozen_string_literal: true

# Calls each method that the contract types on the two session classes,
# the one a session store gives in a request and the one of a controller
# test, and on the flash of a request, on the booted application. It hands
# the contract what each call gave.

require_relative "../../../conformance"

Contracts::Conformance.run("flash_and_session", plan: :required) do |check|
  require "action_controller"
  require "action_controller/test_case"

  raises = lambda do |type, &call|
    call.call
    false
  rescue type
    true
  end
  request = lambda do
    env = Rack::MockRequest.env_for("/")
    ActionDispatch::Request.new(Rails.application.env_config.merge(env))
  end
  methods = %i[[] []= delete keys key? has_key? include? fetch to_hash to_h dig]

  seen = check.observing do
    incoming = request.()
    store = ActionDispatch::Session::CookieStore.new(nil, key: "_conformance")
    stored = ActionDispatch::Request::Session.create(store, incoming, store.default_options)
    sessions = [stored, ActionController::TestSession.new].map do |session|
      check.holds("#{session.class} answers each method the contract types on it") { methods.all? { session.respond_to?(_1) } }
      session[:count] = 1
      read = [session[:count], session["count"]]
      keys = session.keys - ["session_id"]
      held = session.key?(:count)
      deleted = session.delete(:count)
      fetched = [session.fetch(:missing, "none"), session.fetch(:missing) { "absent" }]
      check.holds("#{session.class} raises KeyError for a missing key with no default") { raises.(KeyError) { session.fetch(:missing) } }
      [session.class.name, read, keys, [held, session.key?("count")], deleted, fetched, session.respond_to?(:to_h)]
    end

    controller = ActionController::Base.new
    controller.set_request!(incoming)
    check.holds("a controller's session is the request's") { controller.session.equal?(incoming.session) }
    check.holds("a controller's flash is the request's") { controller.send(:flash).equal?(incoming.flash) }
    check.holds("a request with no session stored gives a disabled ActionDispatch::Request::Session") do
      plain = request.()
      plain.session.instance_of?(ActionDispatch::Request::Session) && !plain.session.enabled?
    end
    check.holds("a test that includes TestProcess reads the TestSession and the FlashHash of its request") do
      test = Object.new.extend(ActionDispatch::TestProcess)
      test.instance_variable_set(:@request, ActionController::TestRequest.create(ActionController::Base))
      test.session.instance_of?(ActionController::TestSession) && test.flash.instance_of?(ActionDispatch::Flash::FlashHash)
    end
    check.holds("a TestSession is a Rack session hash") { ActionController::TestSession < Rack::Session::Abstract::SessionHash }
    check.holds("a controller with no request has no session") { raises.(NoMethodError) { ActionController::Base.new.session } }
    flash = incoming.flash
    flash[:notice] = "Saved"
    flash.now[:alert] = "Now"
    flashes = [flash.class.name, flash.now.class.name, [flash["notice"], flash[:alert]], flash.keys,
      [flash.key?(:notice), flash.key?(:missing)],
      [flash.delete(:alert).equal?(flash) ? "flash" : "other", flash.keep(:notice), flash.discard.equal?(flash) ? "flash" : "other"]]
    check.holds("the flash is empty after each key is deleted") { flash.delete(:notice).empty? }
    { sessions:, flash: flashes }
  end
  check.saw(**seen)
end

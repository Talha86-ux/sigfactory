# frozen_string_literal: true

# Observes Devise's mapping helpers and the two test sign-in methods, and
# hands the contract what they returned. It runs in the target's bundle
# and loads Devise and Warden itself, with no application:
# `Devise::Mapping` is what `devise_for` constructs, and a stand-in warden
# returns one instance of the mapping's class, then nil. The mappings are
# the ones the contract read from the application's routes (`asks`). The
# form holds the loaded files to the plan's digests before this runs, and
# a bundle with no Devise or no Warden leaves the run unresolved.

require_relative "../../../conformance"

Contracts::Conformance.run("devise", application: false, plan: :required) do |check|
  require "devise"
  require "devise/controllers/helpers"
  require "devise/test/controller_helpers"
  require "warden/test/helpers"
  require "rack/mock"

  warden_stub = Struct.new(:record) do
    def authenticate(scope:) = record
  end

  ensure_model = lambda do |name|
    name.split("::").inject(Object) do |mod, part|
      raise "Bad Devise model #{name}" unless part.match?(/\A[A-Z]\w*\z/)
      mod.const_defined?(part, false) ? mod.const_get(part) : mod.const_set(part, Class.new)
    end
  end

  requests = check.asked.fetch("config/routes.rb") || []
  mappings = requests.map do |row|
    options = {}
    options[:class_name] = row.fetch("class_name") if row["class_name"]
    options[:singular] = row.fetch("singular").to_sym if row["singular"]
    # FailureApp includes the application's route helpers at load, and this
    # process has no application. A stand-in keeps Mapping off that file.
    # `routes` constantizes the model while Mapping is built, so the class
    # exists first and answers no Devise modules.
    ensure_model.(row["class_name"] || row.fetch("resource").classify)
    mapping, model, record, host = check.observing do
      mapping = ::Devise::Mapping.new(row.fetch("resource").to_sym, options.merge(failure_app: Class.new))
      ::Devise::Controllers::Helpers.define_helpers(mapping)
      model = mapping.class_name
      host = Class.new do
        include ::Devise::Controllers::Helpers
        def warden = @warden
      end
      [mapping, model, ensure_model.(model).allocate, host]
    end
    present = host.new
    present.instance_variable_set(:@warden, warden_stub.new(record))
    absent = host.new
    absent.instance_variable_set(:@warden, warden_stub.new(nil))
    current = "current_#{mapping.name}"
    signed = "#{mapping.name}_signed_in?"
    check.observing do
      row.merge(
        "name" => mapping.name.to_s,
        "model" => model,
        "current" => present.public_send(current).class.name,
        "missing" => absent.public_send(current).class.name,
        "signed_in" => present.public_send(signed).class.name,
        "signed_out" => absent.public_send(signed).class.name
      )
    end
  end

  sign_host = Class.new do
    def self.setup(*) = nil
    include ::Devise::Test::ControllerHelpers
    attr_accessor :warden
  end
  sign_in_without_resource = begin
    sign_host.new.sign_in
    "accepted"
  rescue ArgumentError
    "ArgumentError"
  end

  # A test signs a record in and out on a real Warden proxy over a bare Rack
  # session. The manager has no strategy, so authenticate answers the record
  # the session holds, or nil.
  check.holds("sign_in and sign_out set and clear the record that Warden authenticates") do
    proxy_for = ->(env) { ::Warden::Proxy.new(env, ::Warden::Manager.new(nil)) }
    signed = Class.new.allocate
    tester = sign_host.new
    tester.warden = proxy_for.(Rack::MockRequest.env_for("/").merge("rack.session" => {}))
    tester.instance_variable_set(:@controller, Object.new)
    check.observing do
      before = tester.warden.authenticate(scope: :user)
      tester.sign_in(signed, scope: :user)
      signed_in = proxy_for.(tester.warden.env).authenticate(scope: :user)
      tester.sign_out(:user)
      signed_out = proxy_for.(tester.warden.env).authenticate(scope: :user)
      before.nil? && signed_in.equal?(signed) && signed_out.nil?
    end
  end

  login_host = Class.new { include ::Warden::Test::Helpers }
  login_as_without_user = begin
    login_host.new.login_as
    "accepted"
  rescue ArgumentError
    "ArgumentError"
  end
  # login_as and logout queue a block for the next request and return.
  check.holds("login_as and logout queue a block for the next request") do
    before = ::Warden._on_next_request.size
    check.observing do
      login_host.new.login_as(Object.new, scope: :user)
      login_host.new.logout(:user)
    end
    queued = ::Warden._on_next_request.size - before
    ::Warden.test_reset!
    queued == 2
  end

  check.saw(mappings:, sign_in_without_resource:, login_as_without_user:)
end

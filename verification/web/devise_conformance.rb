# frozen_string_literal: true

# Observes Devise's mapping helpers and the two test sign-in methods.
# The process loads the target's locked gems. It does not boot the app:
# `Devise::Mapping` is what `devise_for` constructs, and a stand-in warden
# returns one instance of the mapping's class, then nil.

require "digest"
require "json"

plan = JSON.parse(File.read(ARGV.fetch(0)))
if plan["unresolved"]
  puts JSON.pretty_generate(plan)
  exit
end

begin
  require "devise"
  require "devise/controllers/helpers"
  require "devise/test/controller_helpers"
  require "warden/test/helpers"
  require "rack/mock"
rescue LoadError => error
  puts JSON.pretty_generate(unresolved: "Devise conformance could not load Devise (#{error.message})")
  exit
end

loaded = { "devise" => plan.fetch("devise"), "warden" => plan.fetch("warden") }
versions = loaded.all? { |name, version| Gem.loaded_specs[name]&.version.to_s == version }
matched = plan.fetch("sources").all? do |path, row|
  gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
  gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
end
unless versions && matched
  puts JSON.pretty_generate(unresolved: "Devise conformance source mismatch")
  exit
end

WardenStub = Struct.new(:record) do
  def authenticate(scope:) = record
end

def ensure_model(name)
  name.split("::").inject(Object) do |mod, part|
    raise "Bad Devise model #{name}" unless part.match?(/\A[A-Z]\w*\z/)
    mod.const_defined?(part, false) ? mod.const_get(part) : mod.const_set(part, Class.new)
  end
end

requests = plan.fetch("requests")
mappings = requests.map do |row|
  options = {}
  options[:class_name] = row.fetch("class_name") if row["class_name"]
  options[:singular] = row.fetch("singular").to_sym if row["singular"]
  # FailureApp includes the application's route helpers at load, and this
  # process has no application. A stand-in keeps Mapping off that file.
  # `routes` constantizes the model while Mapping is built, so the class
  # exists first and answers no Devise modules.
  ensure_model(row["class_name"] || row.fetch("resource").classify)
  mapping = Devise::Mapping.new(row.fetch("resource").to_sym, options.merge(failure_app: Class.new))
  Devise::Controllers::Helpers.define_helpers(mapping)
  model = mapping.class_name
  record = ensure_model(model).allocate
  host = Class.new do
    include Devise::Controllers::Helpers
    def warden = @warden
  end
  present = host.new
  present.instance_variable_set(:@warden, WardenStub.new(record))
  absent = host.new
  absent.instance_variable_set(:@warden, WardenStub.new(nil))
  current = "current_#{mapping.name}"
  signed = "#{mapping.name}_signed_in?"
  row.merge(
    "name" => mapping.name.to_s,
    "model" => model,
    "current" => present.public_send(current).class.name,
    "missing" => absent.public_send(current).class.name,
    "signed_in" => present.public_send(signed).class.name,
    "signed_out" => absent.public_send(signed).class.name
  )
end

sign_host = Class.new do
  def self.setup(*) = nil
  include Devise::Test::ControllerHelpers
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
proxy_for = ->(env) { Warden::Proxy.new(env, Warden::Manager.new(nil)) }
signed = Class.new.allocate
tester = sign_host.new
tester.warden = proxy_for.(Rack::MockRequest.env_for("/").merge("rack.session" => {}))
tester.instance_variable_set(:@controller, Object.new)
session = { "before" => tester.warden.authenticate(scope: :user) }
tester.sign_in(signed, scope: :user)
session["signed_in"] = proxy_for.(tester.warden.env).authenticate(scope: :user)
tester.sign_out(:user)
session["signed_out"] = proxy_for.(tester.warden.env).authenticate(scope: :user)
unless session == { "before" => nil, "signed_in" => signed, "signed_out" => nil }
  raise "Unexpected sign-in result #{session.transform_values { _1.class.name }}"
end

login_host = Class.new { include Warden::Test::Helpers }
login_as_without_user = begin
  login_host.new.login_as
  "accepted"
rescue ArgumentError
  "ArgumentError"
end
# login_as and logout queue a block for the next request and return.
login_host.new.login_as(signed, scope: :user)
login_host.new.logout(:user)
Warden.test_reset!

puts JSON.pretty_generate(plan.merge(
  "requests" => requests,
  "mappings" => mappings,
  "sign_in_without_resource" => sign_in_without_resource,
  "login_as_without_user" => login_as_without_user,
  "session" => session.transform_values { _1.nil? ? nil : "record" }
))

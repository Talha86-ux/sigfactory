# frozen_string_literal: true

if $PROGRAM_NAME == __FILE__ && ARGV[1]
  require_relative "../dependencies/archive_activation"
  ArchiveActivation.activate(ARGV.fetch(1))
else
  require_relative "../../test/fixture/shop/config/environment"
end

require "digest"
require "json"
require "active_support"
require "active_support/test_case"
require "action_controller"
require "action_dispatch/testing/integration"
require "action_dispatch/testing/test_request"

module RedirectConformance
  TARGET = "/records".freeze

  def self.controller
    instance = ActionController::Base.new
    instance.set_request!(ActionDispatch::TestRequest.create)
    instance.set_response!(ActionDispatch::Response.new)
    instance
  end

  def self.raises?(klass)
    yield
    false
  rescue klass
    true
  end

  def self.probe(status, expected)
    instance = controller
    result = status.nil? ? instance.redirect_to(TARGET) : instance.redirect_to(TARGET, status:)
    response = instance.response
    raise "Unexpected redirect return" unless result.is_a?(Integer) && result == expected && response.status == expected
    raise "Unexpected redirect payload" unless response.location == "http://test.host#{TARGET}" && response.body == ""
    repeated = raises?(AbstractController::DoubleRenderError) { instance.redirect_to("/other") }
    raise "Repeated redirect did not preserve response" unless repeated && response.location == "http://test.host#{TARGET}" && response.status == expected
    session = Class.new(ActionDispatch::IntegrationTest)
    session.app = ->(_) { [response.status, { "location" => response.location }, [""]] }
    test = session.new("synthetic_redirect")
    test.host! "test.host"
    test.get("/")
    status_options = status.nil? ? {} : { status: }
    confirmations = [
      test.assert_redirected_to(TARGET, **status_options),
      test.assert_redirected_to(/records\z/, **status_options),
      test.assert_redirected_to(TARGET, status_options, "redirect must match")
    ]
    raise "Changed assertions" unless confirmations.all? { _1.equal?(true) }
    mismatch = raises?(Minitest::Assertion) { test.assert_redirected_to("/different", **status_options) }
    raise "Different target accepted" unless mismatch
    default_assertion = !raises?(Minitest::Assertion) { test.assert_redirected_to(TARGET) }
    { result:, status: response.status, location: response.location, double_render: repeated, confirmations:, default_assertion: }
  end

# Flash types and :flash go to the flash and not to the response; a key Rails
# does not know is dropped without a word.
def self.flash
  instance = controller
  instance.redirect_to(TARGET, notice: "saved", alert: "late", flash: { extra: 1 }, status: :see_other)
  flash = instance.flash
  ignored_instance = controller
  ignored_instance.redirect_to(TARGET, message: "lost")
  external = controller
  external.redirect_to("https://example.org/away", allow_other_host: true)
    { notice: flash[:notice] == "saved", alert: flash[:alert] == "late", flash: flash[:extra] == 1 && instance.response.status == 303,
    ignored: ignored_instance.flash.empty? && ignored_instance.response.status == 302,
    external: external.response.location == "https://example.org/away" }
end

  # url_for sends a symbol to that name's url helper with no arguments.
  # A helper that needs an argument, and a name with no helper, both raise.
  def self.symbols
    controller = Class.new(ActionController::Base) do
      def root_url = "http://test.host/"

      def user_url(id) = "http://test.host/users/#{id}"
    end
    known_instance = controller.new
    known_instance.set_request!(ActionDispatch::TestRequest.create)
    known_instance.set_response!(ActionDispatch::Response.new)
    known_result = known_instance.redirect_to(:root)
    known = known_result.is_a?(Integer) && known_instance.response.location == "http://test.host/"
    required_instance = controller.new
    required_instance.set_request!(ActionDispatch::TestRequest.create)
    required_instance.set_response!(ActionDispatch::Response.new)
    required = raises?(ArgumentError) { required_instance.redirect_to(:user) }
    missing_instance = controller.new
    missing_instance.set_request!(ActionDispatch::TestRequest.create)
    missing_instance.set_response!(ActionDispatch::Response.new)
    missing = raises?(NoMethodError) { missing_instance.redirect_to(:missing) }
    raise "Symbol redirect dispatch changed" unless known && required && missing
    { known:, required:, missing: }
  end

  def self.run
    rows = [[nil, 302], [:see_other, 303], [307, 307], [304, 304], [:ok, 200]].map { probe(*_1) }
    raise "Unexpected default status acceptance" unless rows.map { _1.fetch(:default_assertion) } == [true, true, true, true, false]
    subscription = ActiveSupport::Notifications.subscribe("redirect_to.action_controller") { |*| }
    begin
      instrumented = probe(:found, 302)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscription)
    end
    unknown = raises?(ArgumentError) { controller.redirect_to(TARGET, status: :unknown_status) }
    raise "Unknown status accepted" unless unknown
    { redirects: rows, instrumented:, unknown_status_rejected: unknown, flash:, symbols: }
  end
end

if $PROGRAM_NAME == __FILE__
  plan = JSON.parse(File.read(ARGV.fetch(0)))
  if plan["unresolved"]
    puts JSON.pretty_generate(plan)
  else
    matched = plan.fetch("sources").all? do |path, row|
      gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
      gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
    end
    result = if matched
               minitest = Gem.loaded_specs.fetch("minitest")
               assertions = plan.dig("assertion_sources", "lib/minitest/assertions.rb")
               exact_assertions = assertions && assertions.fetch("gem") == minitest.full_name &&
                 Digest::SHA256.file(File.join(minitest.full_gem_path, "lib/minitest/assertions.rb")).hexdigest == assertions.fetch("sha256")
               observe = defined?(RunEvidence) ? RunEvidence.method(:observing) : ->(&block) { block.call }
               observe.call { RedirectConformance.run }.merge(plan, minitest: minitest.full_name, exact_assertion_source: !!exact_assertions)
             else
               { unresolved: "redirect conformance requires matching locked sources" }
             end
    puts JSON.pretty_generate(result)
  end
end

# frozen_string_literal: true

# Runs redirect_to in controllers of the booted application: the status a
# redirect returns and gives the response, a second redirect, the
# notification Rails wraps it in, the flash keys, a symbol destination, and
# URL options as keywords and as a Hash.
# It hands the contract each status it saw and what the flash and the
# symbols did.

require_relative "../../../conformance"

Contracts::Conformance.run("redirects", plan: :required) do |check|
  require "action_controller"
  require "action_dispatch/testing/test_request"

  target = "/records"
  location = "http://test.host#{target}"
  raises = lambda do |klass, &block|
    block.call
    false
  rescue klass
    true
  end
  controller = lambda do |klass = ActionController::Base|
    instance = klass.new
    instance.set_request!(ActionDispatch::TestRequest.create)
    instance.set_response!(ActionDispatch::Response.new)
    instance
  end
  redirect = lambda do |status, expected|
    instance = controller.()
    result = status.nil? ? instance.redirect_to(target) : instance.redirect_to(target, status:)
    response = instance.response
    check.holds("redirect_to #{status.inspect} returns the status it gives the response") do
      result.is_a?(Integer) && result == expected && response.status == expected
    end
    check.holds("redirect_to #{status.inspect} sets the location and an empty body") { response.location == location && response.body == "" }
    repeated = raises.(AbstractController::DoubleRenderError) { instance.redirect_to("/other") }
    check.holds("a second redirect raises and keeps the response") do
      repeated && response.location == location && response.status == expected
    end
    { result:, status: response.status }
  end

  seen = check.observing do
    rows = [[nil, 302], [:see_other, 303], [307, 307], [304, 304], [:ok, 200]].map { redirect.(*_1) }
    subscription = ActiveSupport::Notifications.subscribe("redirect_to.action_controller") { |*| }
    begin
      instrumented = redirect.(:found, 302)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscription)
    end
    check.holds("an unknown status symbol raises") do
      raises.(ArgumentError) { controller.().redirect_to(target, status: :unknown_status) }
    end

    # Flash types and :flash go to the flash and not to the response; a
    # key Rails does not know is dropped without a word.
    flashed = controller.()
    flashed.redirect_to(target, notice: "saved", alert: "late", flash: { extra: 1 }, status: :see_other)
    ignored = controller.()
    ignored.redirect_to(target, message: "lost")
    external = controller.()
    external.redirect_to("https://example.org/away", allow_other_host: true)
    flash = { notice: flashed.flash[:notice] == "saved", alert: flashed.flash[:alert] == "late",
              flash: flashed.flash[:extra] == 1 && flashed.response.status == 303,
              ignored: ignored.flash.empty? && ignored.response.status == 302,
              external: external.response.location == "https://example.org/away" }

    # url_for sends a symbol to that name's url helper with no arguments.
    # A helper that needs an argument, and a name with no helper, both raise.
    routed = Class.new(ActionController::Base) do
      def root_url = "http://test.host/"

      def user_url(id) = "http://test.host/users/#{id}"
    end
    known = controller.(routed)
    known_result = known.redirect_to(:root)
    symbols = { known: known_result.is_a?(Integer) && known.response.location == "http://test.host/",
                required: raises.(ArgumentError) { controller.(routed).redirect_to(:user) },
                missing: raises.(NoMethodError) { controller.(routed).redirect_to(:missing) } }
    # A Hash goes to url_for, after its status is taken out. Keywords with
    # no URL before them are that Hash, so a flash type among them is a
    # part of the URL. A Hash may name its options by strings. The routes
    # are a set of the conformance's own.
    routes = ActionDispatch::Routing::RouteSet.new
    routes.draw { get "records/:id" => "records#show" }
    with_routes = Class.new(ActionController::Base) { include routes.url_helpers }
    url = lambda do
      instance = controller.(with_routes)
      # The location of a URL with a query is filtered through the request.
      instance.response.request = instance.request
      instance
    end
    by_keywords = url.()
    given = by_keywords.redirect_to(controller: "records", action: "show", id: 1, status: :see_other, notice: "saved")
    keywords = [given, by_keywords.response.status, by_keywords.response.location, by_keywords.flash[:notice]]
    by_hash = url.()
    given = by_hash.redirect_to({ "controller" => "records", "action" => "show", "id" => 2 }, notice: "saved", status: :see_other)
    from_hash = [given, by_hash.response.status, by_hash.response.location, by_hash.flash[:notice]]
    both = url.()
    given = both.redirect_to({ controller: "records", action: "show", id: 3, status: 307 }, status: 301)
    urls = { keywords:, hash: from_hash, status: [given, both.response.status] }
    { redirects: rows, instrumented:, flash:, symbols:, urls: }
  end
  check.saw(**seen)
end

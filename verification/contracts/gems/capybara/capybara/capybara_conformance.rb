# frozen_string_literal: true

# Observes Capybara's DSL through the rack_test driver on a one-page Rack
# app, and hands the contract what each call returned and the public
# methods of the DSL, the session, the element, and the result. It runs in
# the target's bundle and loads Capybara itself, with no application. The
# form holds the loaded files to the plan's digests before this runs, and
# a bundle with no Capybara leaves the run unresolved.

require_relative "../../../conformance"

Contracts::Conformance.run("capybara", application: false, plan: :required) do |check|
  require "capybara"
  require "capybara/dsl"

  page = <<~HTML
    <!DOCTYPE html>
    <html><body>
      <p>Added</p>
      <span class="types-filter-button">Ruby</span>
      <form>
        <label for="email">Email</label>
        <input id="email" name="email" type="text">
        <label for="freq">Email Frequency</label>
        <select id="freq" name="freq"><option>Twice a week</option></select>
        <label for="user_skip">Skip</label>
        <input id="user_skip" name="user_skip" type="checkbox">
        <button type="button">Save</button>
        <a href="/next">Submit</a>
      </form>
    </body></html>
  HTML
  ::Capybara.app = ->(_env) { [200, { "content-type" => "text/html" }, [page]] }
  ::Capybara.current_driver = :rack_test

  host = Class.new { include ::Capybara::DSL }.new
  returns = {}
  # A call that raises is recorded by the class of its error, so a wrong
  # use shows up as what it raised.
  observe = lambda do |name, &block|
    returns[name] = check.observing { block.call }.class.name
  rescue StandardError => error
    returns[name] = error.class.name
  end

  observe.call("visit") { host.visit("/") }
  observe.call("page") { host.page }
  observe.call("has_content?") { host.page.has_content?("Added") }
  observe.call("has_content_missing") { host.page.has_content?("missing") }
  observe.call("has_select?") { host.page.has_select?("Email Frequency") }
  observe.call("has_select_missing") { host.page.has_select?("Nope") }
  observe.call("all") { host.page.all(".types-filter-button") }
  observe.call("text") { host.page.all(".types-filter-button")[0].text }
  observe.call("session_text") { host.page.text }
  observe.call("within") { host.page.within("form") { "inside" } }
  observe.call("fill_in") { host.fill_in("Email", with: "a@b.c") }
  observe.call("select") { host.select("Twice a week", from: "Email Frequency") }
  observe.call("check") { host.check("Skip") }
  observe.call("uncheck") { host.uncheck("Skip") }
  observe.call("click_link") { host.click_link("Submit") }
  observe.call("click_on") { host.click_on("Save") }
  observe.call("click_button") { host.click_button("Save") }
  observe.call("fill_in_without_with") { host.fill_in("Email") }
  observe.call("visitt") { host.visitt("/") }
  # The block forms run their block and answer its value; the signature
  # keeps them untyped, and the conformance runs the bodies it reads.
  check.holds("using_wait_time sets the wait time in its block") do
    waited = check.observing { host.using_wait_time(0) { host.page.config.default_max_wait_time } }
    waited.zero?
  end
  check.holds("using_session switches sessions in its block") do
    other = check.observing { host.using_session(:other) { host.page } }
    !other.equal?(host.page)
  end

  names = ->(mod) { (mod.public_instance_methods - Object.public_instance_methods).map(&:to_s).uniq.sort }
  check.saw(returns:, methods: {
    "dsl" => names.call(::Capybara::DSL),
    "session" => names.call(::Capybara::Session),
    "element" => names.call(::Capybara::Node::Element),
    "result" => names.call(::Capybara::Result)
  })
end

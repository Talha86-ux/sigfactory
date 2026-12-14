# frozen_string_literal: true

# Observes Capybara's DSL through the rack_test driver on a one-page Rack
# app. The checker does not load Capybara; this process does, from the
# target's bundle, and checks the loaded files against the plan's digests.

require "digest"
require "json"

plan = JSON.parse(File.read(ARGV.fetch(0)))
if plan["unresolved"]
  puts JSON.pretty_generate(plan)
  exit
end

begin
  require "capybara"
  require "capybara/dsl"
rescue LoadError
  puts JSON.pretty_generate(unresolved: "Capybara conformance could not load Capybara")
  exit
end

loaded = Gem.loaded_specs["capybara"]
unless loaded && loaded.version.to_s == plan.fetch("version")
  puts JSON.pretty_generate(unresolved: "Capybara conformance version mismatch")
  exit
end
matched = plan.fetch("sources").all? do |path, row|
  gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
  gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
end
unless matched
  puts JSON.pretty_generate(unresolved: "Capybara conformance source mismatch")
  exit
end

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
app = ->(_env) { [200, { "content-type" => "text/html" }, [page]] }
Capybara.app = app
Capybara.current_driver = :rack_test

host = Class.new { include Capybara::DSL }.new
returns = {}
observe = lambda do |name, &block|
  returns[name] = block.call.class.name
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
waited = host.using_wait_time(0) { [Capybara.default_max_wait_time, host.page.config.default_max_wait_time] }
raise "using_wait_time did not set the wait time #{waited}" unless waited.last.zero?
other = host.using_session(:other) { host.page }
raise "using_session did not switch sessions" if other.equal?(host.page)

names = lambda do |mod|
  (mod.public_instance_methods - Object.public_instance_methods).map(&:to_s).uniq.sort
end
puts JSON.pretty_generate(
  plan.slice("lock", "version", "sources").merge(
    returns:,
    methods: {
      "dsl" => names.call(Capybara::DSL),
      "session" => names.call(Capybara::Session),
      "element" => names.call(Capybara::Node::Element),
      "result" => names.call(Capybara::Result)
    }
  )
)

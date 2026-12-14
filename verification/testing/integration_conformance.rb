# frozen_string_literal: true

activation, evidence_path = ARGV
# With "-" the process stands on the bundle it runs in, as the portable
# check runs it on the app's gems; otherwise it activates the archived
# closure that integration_check.sh installs.
if activation == "-"
  pins = {}
else
  require_relative "../dependencies/archive_activation"
  pins = ArchiveActivation.activate(activation)
end
require "json"
require "digest"
require "active_support"
require "active_support/test_case"
require "action_controller"
require "action_dispatch/testing/integration"

module IntegrationConformance
  def self.raises?(klass)
    yield
    false
  rescue klass
    true
  end

  def self.run
    routes = ActionDispatch::Routing::RouteSet.new
    routes.draw { get "/records/:id", to: ->(_) { [202, { "content-type" => "text/html" }, ["<b>Ready</b>"]] }, as: :record }
    rack = Struct.new(:routes) do
      def call(env)
        status = env.fetch("REQUEST_METHOD") == "POST" ? 201 : 202
        [status, { "content-type" => "text/html" }, ["<main><b>Ready</b></main>"]]
      end
    end.new(routes)
    klass = Class.new(ActionDispatch::IntegrationTest)
    klass.app = rack
    test = klass.new("synthetic_response")
    path = test.record_path(id: "tag", format: :json)
    raise "Changing route helper dispatch" unless path == "/records/tag.json"
    get = test.get(path, params: { status: ["new", "ready"] })
    post = test.post(path, params: { status: "ready" }, as: :json)
    raise "Unexpected request results" unless [get, post] == [202, 201] && get.is_a?(Integer) && post.is_a?(Integer)
    response = test.assert_response(201)
    symbolic = test.assert_response(:success)
    raise "Unexpected assertion result" unless response == true && symbolic == true
    text = test.assert_select("b", "Ready")
    count = test.assert_select("b", 1)
    block_input = nil
    regexp = test.assert_select("b", /Ready/) { |nodes| block_input = nodes }
    empty = test.assert_select("p", 0)
    no_body = test.assert_select("body", 0)
    matches = [text, count, regexp, empty]
    raise "Unexpected selection results" unless matches.all? { _1.is_a?(Nokogiri::XML::NodeSet) } &&
      regexp.equal?(block_input) && empty.empty? && no_body.nil?
    raise "Invalid assertions succeeded" unless
      raises?(Minitest::Assertion) { test.assert_select("b", 2) } &&
      raises?(ArgumentError) { test.assert_select("b", :invalid) } &&
      raises?(ArgumentError) { test.get(path, unknown: 1) }
    { get:, post:, response:, symbolic:, selection_classes: matches.map { _1.class.name },
      zero_body_class: no_body.class.name, invalid_cases: 3 }
  end
end

evidence = JSON.parse(File.read(evidence_path))
if evidence["unresolved"]
  puts JSON.pretty_generate(evidence)
  exit
end
evidence.each do |path, row|
  gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
  raise "Missing pinned source #{path}" unless gem
  raise "Changed source #{path}" unless Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
end
puts JSON.pretty_generate(IntegrationConformance.run.merge(activation: pins, evidence:))

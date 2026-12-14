# frozen_string_literal: true

# Calls head and respond_to on a controller of the booted shop: head gives
# true with an empty 204 response and refuses a second render, each
# registered format runs its own arm (a redirect for HTML, head for Turbo
# Stream where turbo-rails registers it), a format with no block gives
# nil, an unregistered format raises, and the first block of a format
# wins. It hands the contract what it saw.

require_relative "../../../conformance"

Contracts::Conformance.run("controller_responses", plan: :required) do |check|
  require "action_controller"
  require "action_dispatch/testing/test_request"

  controller = lambda do |accept|
    instance = ActionController::Base.new
    instance.set_request!(ActionDispatch::TestRequest.create("HTTP_ACCEPT" => accept))
    instance.set_response!(ActionDispatch::Response.new)
    instance
  end
  raises = lambda do |klass, &block|
    block.call
    false
  rescue klass
    true
  end

  seen = check.observing do
    turbo = check.part?(:turbo)
    media = { "html" => "text/html" }
    if turbo
      mime = "text/vnd.turbo-stream.html"
      Mime::Type.register(mime, :turbo_stream) unless Mime[:turbo_stream]
      check.holds("turbo-rails registers the Turbo Stream type") { Mime[:turbo_stream].to_s == mime }
      media["turbo_stream"] = mime
    end

    plain = controller.("text/html")
    result = plain.head(:no_content)
    check.holds("head gives true with an empty 204 response") { result == true && plain.response.status == 204 && plain.response.body == "" }
    double_render = raises.(AbstractController::DoubleRenderError) { plain.head(:accepted) }
    check.holds("a second head raises") { double_render }

    formats = media.to_h do |format, accept|
      instance = controller.(accept)
      selected = []
      given = instance.respond_to do |reply|
        reply.html { selected << "html"; instance.redirect_to("/records") }
        reply.turbo_stream { selected << "turbo_stream"; instance.head(:no_content) } if turbo
      end
      expected = format == "html" ? [302, 302] : [true, 204]
      check.holds("the #{format} arm runs and gives its value") { selected == [format] && [given, instance.response.status] == expected }
      [format, { result: given, status: instance.response.status, selected: selected.first }]
    end
    no_block = controller.("text/html").respond_to { |reply| reply.html }
    missing = raises.(ActionController::UnknownFormat) { controller.("application/json").respond_to { |reply| reply.html { true } } }
    duplicate = controller.("text/html").respond_to do |reply|
      reply.html { true }
      reply.html { false }
    end
    { head: { result: true, status: 204, double_render: }, formats:, no_block:, unknown_format: missing, duplicate: }
  end
  check.saw(**seen)
end

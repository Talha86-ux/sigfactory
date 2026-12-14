# frozen_string_literal: true

require "digest"
require "json"
require_relative "../../test/fixture/shop/config/environment"
require "action_controller"
require "action_dispatch/testing/test_request"

module ControllerResponseConformance
  def self.controller(accept)
    controller = ActionController::Base.new
    controller.set_request!(ActionDispatch::TestRequest.create("HTTP_ACCEPT" => accept))
    controller.set_response!(ActionDispatch::Response.new)
    controller
  end

  def self.raises?(klass)
    yield
    false
  rescue klass
    true
  end

  def self.run(turbo)
    media = { "html" => "text/html" }
    if turbo
      mime = "text/vnd.turbo-stream.html"
      Mime::Type.register(mime, :turbo_stream) unless Mime[:turbo_stream]
      raise "Unexpected Turbo MIME type" unless Mime[:turbo_stream].to_s == mime
      media["turbo_stream"] = mime
    end

    plain = controller("text/html")
    result = plain.head(:no_content)
    raise "Unexpected head result" unless result == true && plain.response.status == 204 && plain.response.body == ""
    double_render = raises?(AbstractController::DoubleRenderError) { plain.head(:accepted) }
    raise "Second head accepted" unless double_render

    formats = media.to_h do |format, accept|
      instance = controller(accept)
      selected = []
      result = instance.respond_to do |reply|
        reply.html { selected << "html"; instance.redirect_to("/records") }
        reply.turbo_stream { selected << "turbo_stream"; instance.head(:no_content) } if turbo
      end
      expected = format == "html" ? [302, 302] : [true, 204]
      raise "Unexpected selected response" unless selected == [format] && [result, instance.response.status] == expected
      [format, { result:, status: instance.response.status, selected: selected.first }]
    end
    no_block = controller("text/html").respond_to { |reply| reply.html }
    raise "Expected nil without a response block" unless no_block.nil?
    missing = raises?(ActionController::UnknownFormat) { controller("application/json").respond_to { |reply| reply.html { true } } }
    raise "Unregistered response selected" unless missing
    duplicate = controller("text/html").respond_to do |reply|
      reply.html { true }
      reply.html { false }
    end
    raise "Duplicate registration changed the first block" unless duplicate == true
    { head: { result: true, status: 204, double_render: }, formats:, no_block:, unknown_format: missing, duplicate: }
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
    observations = matched ? ControllerResponseConformance.run(plan["turbo"]).merge(plan) : { unresolved: "controller response source mismatch" }
    puts JSON.pretty_generate(observations)
  end
end

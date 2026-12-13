# frozen_string_literal: true

# Declare the request helpers of ActionController::TestCase from the locked
# source: each helper forwards its keywords to process with its own HTTP
# method, so it takes process's keywords but method. The result is left
# untyped: process returns the test response, whose class this contract
# does not declare.
require "prism"
require_relative "../web/portable_parameters"

module PortableControllerTests
  VERBS = %w[get post patch put delete head].freeze
  PROCESS = "def process(action, method: \"GET\", params: nil, session: nil, body: nil, flash: {}, format: nil, xhr: false, as: nil)"
  MARKERS = { "actionpack" => { "lib/action_controller/test_case.rb" => [
    "class TestCase < ActiveSupport::TestCase", "module Behavior", "include Behavior", PROCESS,
    *VERBS.flat_map { ["def #{_1}(action, **args)", "process(action, method: \"#{_1.upcase}\", **args)"] }
  ] } }.freeze
  # The value each keyword takes, a hypothesis from the arguments tests
  # write, as in the integration contract.
  KEYWORDS = {
    "params" => "request_params", "session" => "::Hash[::String | ::Symbol, untyped]?", "body" => "::String?",
    "flash" => "::Hash[::String | ::Symbol, untyped]", "format" => "(::Symbol | ::String)?", "xhr" => "bool", "as" => "::Symbol?"
  }.freeze

  # The keywords of the locked process, read from its marker line.
  def self.process_keywords
    node = Prism.parse("#{PROCESS}\nend").value.statements.body.first
    node.parameters.keywords.map { _1.name.to_s }
  end

  def self.render(lock, cache, text, assertions)
    classes = assertions.fetch(:classes).select { _1[:parent] == "ActionController::TestCase" }
    return [text, { unresolved: "no controller test subclasses" }] if classes.empty?
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return [text, { unresolved: "missing matching controller test sources" }] unless sources
    keywords = process_keywords - ["method"]
    raise "Unexpected process keywords #{keywords}" unless keywords == KEYWORDS.keys
    arguments = KEYWORDS.map { "?#{_1}: #{_2}" }.join(", ")
    rbs = +<<~RBS
      class ::ActionController::TestCase
        type request_value = ::String | ::Integer | ::Float | bool | nil | ::Array[request_value] | ::Hash[::String | ::Symbol, request_value]
        type request_params = ::Hash[::String | ::Symbol, request_value] | nil
    RBS
    VERBS.each { rbs << "  def #{_1}: (::Symbol | ::String, #{arguments}) -> untyped\n" }
    rbs << "end\n"
    [text + rbs, { classes: classes.size, sources:, process: process_keywords,
      assumptions: ["standard Rails controller test case", "normal returns for standard request values"] }]
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:sources]
    ruby = <<~RUBY
      class SigfactoryControllerTestProbe < ActionController::TestCase
        def listed = get(:index, params: { names: ["new"] })
        def created = post("create", params: { item: { flag: true } }, as: :json, xhr: true)
        def wrong_params = get(:index, params: 1)
        def wrong_keyword = get(:index, headers: nil)
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryControllerTestProbe < ::ActionController::TestCase
        def listed: () -> untyped
        def created: () -> untyped
        def wrong_params: () -> untyped
        def wrong_keyword: () -> untyped
      end
    RBS
    diagnostics = Portable.measure({ "app/controller_test_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[4, "Ruby::ArgumentTypeMismatch"], [5, "Ruby::UnexpectedKeywordArgument"]]
    raise "Unexpected controller test probe diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: expected.size }
  end
end

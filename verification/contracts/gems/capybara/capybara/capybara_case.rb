# frozen_string_literal: true

# A made-up run of the Capybara contract that its tests share: what a
# conformance listed, and what the module the contract was moved from
# wrote for it.

require_relative "capybara"

module CapybaraCase
  # The public methods a made-up conformance listed: those the contract
  # types, and a few it leaves untyped.
  METHODS = {
    "session" => (Contracts::Capybara::SESSION_EXACT.keys + %w[driver []]).sort,
    "element" => %w[[] click text],
    "result" => %w[[] each size],
    "dsl" => (Contracts::Capybara::DSL_EXACT.keys + %w[driver]).sort
  }.freeze

  # What the module that this contract was moved from wrote for this run.
  WRITTEN = <<~RBS
    class ::ActionDispatch::IntegrationTest
    end
    module ::Capybara
    end
    class ::Capybara::Session
      def visit: (untyped) -> untyped
      def click_button: (*untyped, **untyped) -> ::Capybara::Node::Element
      def click_link: (*untyped, **untyped) -> ::Capybara::Node::Element
      def click_on: (*untyped, **untyped) -> ::Capybara::Node::Element
      def click_link_or_button: (*untyped, **untyped) -> ::Capybara::Node::Element
      def fill_in: (*untyped, with: untyped, **untyped) -> ::Capybara::Node::Element
      def select: (*untyped, **untyped) -> ::Capybara::Node::Element
      def check: (*untyped, **untyped) -> ::Capybara::Node::Element?
      def uncheck: (*untyped, **untyped) -> ::Capybara::Node::Element?
      def has_content?: (*untyped, **untyped) -> bool
      def has_text?: (*untyped, **untyped) -> bool
      def has_select?: (*untyped, **untyped) -> bool
      def all: (*untyped, **untyped) ?{ (untyped) -> untyped } -> ::Capybara::Result
      def find_all: (*untyped, **untyped) ?{ (untyped) -> untyped } -> ::Capybara::Result
      def within: (*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped
      def within_element: (*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped
      def text: (?untyped, ?normalize_ws: bool) -> ::String
      def using_wait_time: (untyped) { (*untyped) -> untyped } -> untyped
      def []: (*untyped) -> untyped
      def driver: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
    end
    module ::Capybara::Node
    end
    class ::Capybara::Node::Element
      def text: (?untyped, ?normalize_ws: bool) -> ::String
      def []: (*untyped) -> untyped
      def click: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
    end
    class ::Capybara::Result
      def []: (*untyped) -> untyped
      def each: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
      def size: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
    end
    module ::Capybara::DSL
      def visit: (untyped) -> untyped
      def click_button: (*untyped, **untyped) -> ::Capybara::Node::Element
      def click_link: (*untyped, **untyped) -> ::Capybara::Node::Element
      def click_on: (*untyped, **untyped) -> ::Capybara::Node::Element
      def click_link_or_button: (*untyped, **untyped) -> ::Capybara::Node::Element
      def fill_in: (*untyped, with: untyped, **untyped) -> ::Capybara::Node::Element
      def select: (*untyped, **untyped) -> ::Capybara::Node::Element
      def check: (*untyped, **untyped) -> ::Capybara::Node::Element?
      def uncheck: (*untyped, **untyped) -> ::Capybara::Node::Element?
      def has_content?: (*untyped, **untyped) -> bool
      def has_text?: (*untyped, **untyped) -> bool
      def has_select?: (*untyped, **untyped) -> bool
      def all: (*untyped, **untyped) ?{ (untyped) -> untyped } -> ::Capybara::Result
      def find_all: (*untyped, **untyped) ?{ (untyped) -> untyped } -> ::Capybara::Result
      def within: (*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped
      def within_element: (*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped
      def text: (?untyped, ?normalize_ws: bool) -> ::String
      def using_wait_time: (untyped) { (*untyped) -> untyped } -> untyped
      def page: () -> ::Capybara::Session
      def using_session: (*untyped) { (*untyped) -> untyped } -> untyped
      def driver: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
    end
    class ::ActionDispatch::IntegrationTest
      include ::Capybara::DSL
    end
  RBS
end

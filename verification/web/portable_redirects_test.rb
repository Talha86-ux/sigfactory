# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_redirects"

class PortableRedirectsTest < Minitest::Test
  def observation(paths, unresolved = {})
    { observation: { "paths" => paths, "unresolved_helpers" => unresolved } }
  end

  def test_symbol_destinations_are_named_routes_with_no_required_parts
    routes = observation([
      { "name" => "root_path", "required" => [] },
      { "name" => "user_path", "required" => ["id"] },
      { "name" => "search_path", "required" => [] }
    ], { "repo_path" => "path segment constraint" })
    assert_equal %w[root search], PortableRedirects.symbol_destinations(routes)
    assert_equal "user", PortableRedirects.refused_symbol(routes, %w[root search])
  end

  def test_an_untyped_route_is_not_a_symbol_destination
    routes = observation([{ "name" => "page_path", "required" => [] }], { "page_path" => "path segment constraint" })
    assert_empty PortableRedirects.symbol_destinations(routes)
    assert_nil PortableRedirects.refused_symbol(routes, [])
  end
end

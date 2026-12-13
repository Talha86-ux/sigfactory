# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_route_queries"

class PortableRouteQueriesTest < Minitest::Test
  def test_collects_literal_keywords_in_integration_test_bodies
    path = "test/parcel_search_test.rb"
    files = { path => <<~RUBY }
      class ParcelSearchTest < ActionDispatch::IntegrationTest
        test "search" do
          get search_path(id: "ticket", page: 2)
          get other.search_path(token: "ignore")
          get search_path(**filters)
          get search_path(id: "ignore", **filters)
        end
        def self.build
          search_path(class_key: "ignore")
        end
      end
    RUBY
    assert_equal [{ helper: "search_path", key: "id", path:, line: 3, sha256: Digest::SHA256.hexdigest(files.fetch(path)) }],
      PortableRouteQueries.call_sites(files)
  end
  def test_collects_literal_keywords_in_controller_test_bodies
    path = "test/functional/parcels_controller_test.rb"
    files = { path => <<~RUBY }
      class ParcelsControllerTest < ActionController::TestCase
        test "redirect" do
          assert_redirected_to sign_in_path(origin: "/parcels")
        end
      end
    RUBY
    assert_equal [{ helper: "sign_in_path", key: "origin", path:, line: 3, sha256: Digest::SHA256.hexdigest(files.fetch(path)) }],
      PortableRouteQueries.call_sites(files)
  end
end

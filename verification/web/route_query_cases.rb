# frozen_string_literal: true

require_relative "route_plan_conformance"

routes = ActionDispatch::Routing::RouteSet.new
routes.draw do
  get "search" => "parcels#search", as: :search
  resources :parcels, only: :show
end
helpers = routes.url_helpers
search = RoutePlanConformance.observe_helper(helpers, "search_path", [], true)
parcel = RoutePlanConformance.observe_helper(helpers, "parcel_path", [:id], true)
search_options = RoutePlanConformance.query_options(helpers, search, %w[id host q])
parcel_options = RoutePlanConformance.query_options(helpers, parcel, %w[id q])
raise "Search id was not a query key" unless search_options.fetch(:query_keys) == %w[id q]
raise "Reserved option treated as query" unless search_options.fetch(:unresolved_query_keys) == { "host" => "reserved Rails option" }
raise "Path id was treated as query" unless parcel_options == { query_keys: ["q"], unresolved_query_keys: { "id" => "required path key" } }
puts "Validated query keys, a required path key and a reserved Rails option."

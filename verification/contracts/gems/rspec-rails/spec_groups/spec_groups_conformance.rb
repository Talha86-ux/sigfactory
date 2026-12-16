# frozen_string_literal: true

# Ask RSpec to configure invented groups without reading a spec or
# running an example. The file names are inputs to the metadata rule.
require_relative "../../../conformance"
require_relative "spec_groups"

# The Rails meta gem also needs Bundler, which has no archive in the lock.
# RSpec Rails already brings in Railties and Action Pack.
Contracts::Conformance.run("spec_groups", on: :archives, dependencies_of: %w[rspec-rails actionmailbox]) do |check|
  require "rails"
  require "action_controller/railtie"
  require "action_mailbox"
  # A browser adapter may ask for a Rack endpoint when it loads.
  # Give it an empty shop without booting an application or serving a request.
  class ParcelShop < Rails::Application
    config.root = __dir__
    config.secret_key_base = "parcel" * 16
  end
  check.observing { require "rspec/rails" }
  config = RSpec.configuration
  check.observing { config.infer_spec_type_from_file_location! }
  plain = RSpec.describe("parcel") {}
  shared = plain.included_modules.map(&:name) & Contracts::SpecGroups::SHARED
  groups = Contracts::SpecGroups::GROUPS.keys.to_h do |type|
    group = RSpec.describe("parcel", type: type.to_sym) {}
    check.holds("the same matchers for #{type}") { (shared - group.included_modules.map(&:name)).empty? }
    names = group.included_modules.map(&:name) & Contracts::SpecGroups::GROUPS.values
    check.holds("only one group module for #{type}") { names.one? }
    # The concerns the module recorded come into the group ahead of it,
    # though the module's own ancestors need not show them.
    mod = Object.const_get(names.first)
    check.holds("the module is registered for #{type} alone") do
      config.instance_variable_get(:@include_modules).instance_variable_get(:@items_and_filters).any? do |item, filters|
        item.equal?(mod) && filters == { type: type.to_sym }
      end
    end
    depended = mod.instance_variable_get(:@_dependencies) || []
    check.holds("the #{type} group includes the concerns its module depends on, ahead of it") do
      ancestors = group.ancestors
      depended.all? { (at = ancestors.index(_1)) && at > ancestors.index(mod) }
    end
    [type, names.first]
  end
  folders = Contracts::SpecGroups::FOLDERS.keys.to_h do |folder|
    metadata = { file_path: "./spec/#{folder}/parcel_spec.rb" }
    config.apply_derived_metadata_to(metadata)
    [folder, metadata.fetch(:type).to_s]
  end
  check.observing do
    model = RSpec.describe("parcel", type: :model) {}
    check.holds("the model group itself defines the assertion") do
      model.public_instance_methods(false).include?(:assert) && model.instance_method(:assert).parameters == [[:rest, :args], [:block, :block]]
    end
    check.holds("the assertion reaches the assertion object") { model.new.assert(true) }
    check.holds("an untyped group has no assertion from the adapter") { !plain.public_method_defined?(:assert) }
  end
  module ParcelHelper
    def parcel_label = "parcel"
  end
  check.observing do
    group = RSpec.describe(ParcelHelper, type: :helper) {}
    example = group.new
    check.holds("the module named by the group supplies its methods") do
      group.described_class.equal?(ParcelHelper) && group.helper_class.equal?(ParcelHelper) && example.parcel_label == "parcel"
    end
    example.setup_with_controller
    routes = ActionDispatch::Routing::RouteSet.new
    routes.draw { get "/parcel", to: "parcels#show", as: :parcel }
    controller = example.controller
    controller.extend(routes.url_helpers)
    check.holds("a route of the test controller reaches the group") { example.parcel_path == "/parcel" }
  end
  explicit = { file_path: "./spec/requests/parcel_spec.rb", type: :helper }
  config.apply_derived_metadata_to(explicit)
  check.saw(shared:, groups:, folders:, explicit: explicit.fetch(:type).to_s)
end

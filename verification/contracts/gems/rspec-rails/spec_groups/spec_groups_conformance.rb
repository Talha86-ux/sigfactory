# frozen_string_literal: true

# Ask RSpec to configure invented groups without reading a spec or
# running an example. The file names are inputs to the metadata rule.
require_relative "../../../conformance"
require_relative "spec_groups"

Contracts::Conformance.run("spec_groups", on: :archives, dependencies_of: %w[rails rspec-rails]) do |check|
  require "rails/all"
  # A browser adapter may ask for a Rack endpoint when it loads.
  # Give it an empty shop without booting an application or serving a request.
  class ParcelShop < Rails::Application
    config.root = __dir__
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
    [type, names.first]
  end
  folders = Contracts::SpecGroups::FOLDERS.keys.to_h do |folder|
    metadata = { file_path: "./spec/#{folder}/parcel_spec.rb" }
    config.apply_derived_metadata_to(metadata)
    [folder, metadata.fetch(:type).to_s]
  end
  explicit = { file_path: "./spec/requests/parcel_spec.rb", type: :helper }
  config.apply_derived_metadata_to(explicit)
  check.saw(shared:, groups:, folders:, explicit: explicit.fetch(:type).to_s)
end

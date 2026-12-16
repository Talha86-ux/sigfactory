# frozen_string_literal: true

# Which module a Rails spec group gets for a metadata type, and which
# folders supply a missing type. No spec file is loaded here.
require_relative "../../../contract"

module Contracts
  class SpecGroups < Contract
    about "Rails includes its matchers in every group and the module for its type in each typed group. When the helper enables file location inference, a matching folder supplies a missing type."
    stands_on "rspec-rails", "lib/rspec/rails/configuration.rb" => [
      "RSpec::Rails.add_test_type_configurations: config.include RSpec::Rails::ControllerExampleGroup, type: :controller",
      "RSpec::Rails.initialize_configuration: add_test_type_configurations(config)",
      "RSpec::Rails#infer_spec_type_from_file_location!: metadata[:type] ||= type"
    ]
    at_run_time "type", free: "the group names a type or the file path supplies one where the helper enables it"
    at_run_time "directory mappings", guarded: "the rules use only the directory mappings the loaded library holds"
    assumes "the application does not replace RSpec's configuration or change the module filters after the helper loads"
    observed_by "spec_groups_conformance", on: :archives

    BY = %w[RSpec::Rails.add_test_type_configurations RSpec::Rails.initialize_configuration RSpec::Rails#infer_spec_type_from_file_location!].freeze
    GROUPS = {
      "controller" => "RSpec::Rails::ControllerExampleGroup",
      "helper" => "RSpec::Rails::HelperExampleGroup",
      "request" => "RSpec::Rails::RequestExampleGroup",
      "routing" => "RSpec::Rails::RoutingExampleGroup",
      "feature" => "RSpec::Rails::FeatureExampleGroup"
    }.freeze
    FOLDERS = { "controllers" => "controller", "helpers" => "helper", "requests" => "request", "integration" => "request",
                "api" => "request", "routing" => "routing", "features" => "feature" }.freeze
    SHARED = %w[RSpec::Rails::Matchers].freeze
    spec_groups GROUPS, shared: SHARED, folders: FOLDERS, by: BY
    SEEN = { "shared" => SHARED, "groups" => GROUPS, "folders" => FOLDERS, "explicit" => "helper" }.freeze

    def self.write(page)
      page.observed(**SEEN)
    end
  end
end

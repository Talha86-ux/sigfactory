# frozen_string_literal: true

# Which module a Rails spec group gets for a metadata type, with the
# concerns that module depends on, and which folders supply a missing
# type. No spec file is loaded here.
require_relative "../../../contract"

module Contracts
  class SpecGroups < Contract
    about "Rails includes its matchers in every group and the registered module for its type in each typed group, with the concerns that module depends on ahead of it. When the helper enables file location inference, a matching folder supplies a missing type."
    stands_on "rspec-rails", "lib/rspec/rails/configuration.rb" => [
      "RSpec::Rails.add_test_type_configurations: config.include RSpec::Rails::ControllerExampleGroup, type: :controller",
      "RSpec::Rails.initialize_configuration: add_test_type_configurations(config)",
      "RSpec::Rails#infer_spec_type_from_file_location!: metadata[:type] ||= type"
    ]
    # A group module is a concern, and it keeps the concerns it includes
    # out of its ancestors until a group includes it.
    stands_on "activesupport", "lib/active_support/concern.rb" => [
      "ActiveSupport::Concern#append_features: @_dependencies.each { |dep| base.include(dep) }"
    ]
    at_run_time "type", free: "the group names a type or the file path supplies one where the helper enables it"
    at_run_time "module filters", guarded: "the configuration holds the module with the type alone as its filter"
    at_run_time "directory mappings", guarded: "the rules use only the directory mappings the loaded library holds"
    at_run_time "@_dependencies", free: "the facts read the concerns each group module recorded in the booted app, which the include adds in that order"
    assumes "the application does not replace RSpec's configuration or change the module filters after the helper loads"
    observed_by "spec_groups_conformance", on: :archives

    BY = %w[RSpec::Rails.add_test_type_configurations RSpec::Rails.initialize_configuration RSpec::Rails#infer_spec_type_from_file_location!
            ActiveSupport::Concern#append_features].freeze
    GROUPS = {
      "controller" => "RSpec::Rails::ControllerExampleGroup",
      "mailbox" => "RSpec::Rails::MailboxExampleGroup",
      "helper" => "RSpec::Rails::HelperExampleGroup",
      "request" => "RSpec::Rails::RequestExampleGroup",
      "routing" => "RSpec::Rails::RoutingExampleGroup",
      "feature" => "RSpec::Rails::FeatureExampleGroup"
    }.freeze
    FOLDERS = { "mailboxes" => "mailbox", "controllers" => "controller", "helpers" => "helper", "requests" => "request", "integration" => "request",
                "api" => "request", "routing" => "routing", "features" => "feature" }.freeze
    SHARED = %w[RSpec::Rails::Matchers].freeze
    spec_groups GROUPS, shared: SHARED, folders: FOLDERS, by: BY
    SEEN = { "shared" => SHARED, "groups" => GROUPS, "folders" => FOLDERS, "explicit" => "helper" }.freeze

    def self.write(page)
      page.observed(**SEEN)
    end
  end
end

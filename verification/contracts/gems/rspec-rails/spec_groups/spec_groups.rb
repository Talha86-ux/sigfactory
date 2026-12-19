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
    stands_on "rspec-core", "lib/rspec/core/metadata.rb" => [
      "RSpec::Core::Metadata::ExampleGroupHash#described_class: candidate = metadata[:description_args].first"
    ]
    stands_on "rspec-rails", "lib/rspec/rails/example/helper_example_group.rb" => [
      "RSpec::Rails::HelperExampleGroup::ClassMethods#determine_constant_from_test_name: described_class if yield(described_class)"
    ]
    stands_on "actionview", "lib/action_view/test_case.rb" => [
      "ActionView::TestCase::Behavior::ClassMethods#determine_default_helper_class: Module === constant && !(Class === constant)",
      "ActionView::TestCase::Behavior::ClassMethods#helper_class: @helper_class ||= determine_default_helper_class(name)",
      "ActionView::TestCase::Behavior::ClassMethods#new: include_helper_modules!",
      "ActionView::TestCase::Behavior::ClassMethods#include_helper_modules!: include _helpers",
      "ActionView::TestCase::Behavior#setup_with_controller: @controller = controller_class.new",
      "ActionView::TestCase::Behavior#method_missing: @controller.__send__(selector, ...)"
    ]
    stands_on "actionpack", "lib/abstract_controller/helpers.rb" => [
      "AbstractController::Helpers::Resolution#modules_for_helpers: module_or_helper_prefix",
      "AbstractController::Helpers::ClassMethods#helper: _helpers_for_modification.include(mod)"
    ]
    at_run_time "described helper", free: "only a constant that names a module as the first argument of an outer helper group supplies methods"
    at_run_time "helper routes", assumed: "the test controller uses the routes of the application"
    assumes "the group does not replace its described class or helper class and runs the controller setup before it calls a route"
    HELPER = "RSpec::Rails::HelperExampleGroup"
    helper_tests HELPER, by: %w[RSpec::Core::Metadata::ExampleGroupHash#described_class
      RSpec::Rails::HelperExampleGroup::ClassMethods#determine_constant_from_test_name
      ActionView::TestCase::Behavior::ClassMethods#determine_default_helper_class
      ActionView::TestCase::Behavior::ClassMethods#helper_class ActionView::TestCase::Behavior::ClassMethods#new
      ActionView::TestCase::Behavior::ClassMethods#include_helper_modules!
      AbstractController::Helpers::Resolution#modules_for_helpers AbstractController::Helpers::ClassMethods#helper]
    routed_tests HELPER, by: %w[ActionView::TestCase::Behavior#setup_with_controller ActionView::TestCase::Behavior#method_missing]

    stands_on "rspec-rails", "lib/rspec/rails/adapters.rb" => [
      "RSpec::Rails::MinitestAssertionAdapter::ClassMethods#assertion_method_names: m.to_s =~ /^(assert|flunk|refute)/",
      "RSpec::Rails::MinitestAssertionAdapter::ClassMethods#define_assertion_delegators: assertion_delegator.send(m.to_sym, *args, &block)",
      "RSpec::Rails::MinitestAssertionAdapter#assertion_delegator: @assertion_delegator ||= AssertionDelegator.new"
    ]
    at_run_time "assertion names", guarded: "the assertion module has the public method when the helper loads"
    assumes "the adapter still calls define_assertion_delegators on inclusion and the delegator includes the same assertion module"
    ADAPTER = "RSpec::Rails::MinitestAssertionAdapter"
    INSTALL = "#{ADAPTER}::ClassMethods#define_assertion_delegators"
    answers "#{ADAPTER}#assert", "(*untyped args) ?{ (?) -> untyped } -> untyped",
      by: [INSTALL, "#{ADAPTER}::ClassMethods#assertion_method_names", "#{ADAPTER}#assertion_delegator"],
      answered_by: INSTALL, on_include: "RSpec::Rails::Assertions#assert",
      untyped: "the group passes the arguments and block to the assertion object and leaves the result untyped"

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
      "model" => "RSpec::Rails::ModelExampleGroup",
      "mailbox" => "RSpec::Rails::MailboxExampleGroup",
      "helper" => "RSpec::Rails::HelperExampleGroup",
      "request" => "RSpec::Rails::RequestExampleGroup",
      "routing" => "RSpec::Rails::RoutingExampleGroup",
      "feature" => "RSpec::Rails::FeatureExampleGroup"
    }.freeze
    FOLDERS = { "models" => "model", "mailboxes" => "mailbox", "controllers" => "controller", "helpers" => "helper", "requests" => "request", "integration" => "request",
                "api" => "request", "routing" => "routing", "features" => "feature" }.freeze
    SHARED = %w[RSpec::Rails::Matchers].freeze
    spec_groups GROUPS, shared: SHARED, folders: FOLDERS, by: BY
    SEEN = { "shared" => SHARED, "groups" => GROUPS, "folders" => FOLDERS, "explicit" => "helper" }.freeze

    # The folder of the group that names its own type in the conformance.
    NAMED_IN = "requests"

    # Lean decides what the conformance saw against the tables the contract
    # types, and the type a group named in a folder of another type kept.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      strings = ->(list) { lean.list(list.map { lean.string(_1) }) }
      table = ->(hash) { lean.list(hash.map { |key, value| lean.tuple(lean.string(key), lean.string(value)) }) }
      lean.decide "agrees", strings.(seen.fetch("shared")), strings.(SHARED), table.(seen.fetch("groups")), table.(GROUPS),
        table.(seen.fetch("folders")), table.(FOLDERS), lean.string(SEEN.fetch("explicit")), lean.string(seen.fetch("explicit")), lean.string(NAMED_IN),
        about: "Every group got the matchers, each type its module, each folder its type, and a type the group named stayed."
    end

    def self.write(page)
      page.observed(**SEEN)
    end
  end
end

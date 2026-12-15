# frozen_string_literal: true

# What the contract writes for a made-up run with one literal devise_for
# and test classes that include each helper module, as the module it was
# moved from wrote it, and where it writes nothing. The shop holds no
# Devise, so the shop pipeline does not run this contract; this test
# holds its bytes. The uses of `examples` run against those bytes too.

require "minitest/autorun"
require "tmpdir"
require_relative "../../../contract_case"
require_relative "devise_case"

class DeviseTest < Minitest::Test
  include Contracts::ContractCase

  # The evidence of the locked files, as a run on a lock would give it.
  SOURCES = Contracts::Devise.premises.flat_map { |gem, files| files.keys.map { [_1, { "gem" => "#{gem}-0.0.0", "sha256" => "0" * 64, "lines" => [1] }] } }.to_h.freeze

  def run_on(routes: DeviseCase::ROUTES, files: DeviseCase::FILES, seen: DeviseCase::SEEN, **rest)
    Dir.mktmpdir do |root|
      if routes
        FileUtils.mkdir_p(File.join(root, "config"))
        File.write(File.join(root, "config/routes.rb"), routes)
      end
      written("devise", text: DeviseCase::BEFORE, files:, root:, sources: SOURCES, seen:, **rest)
    end
  end

  def test_a_mapping_and_the_test_helpers_are_written_as_before
    text, report = run_on
    assert_equal DeviseCase::WRITTEN, text
    assert_equal [DeviseCase::MAPPING], report[:mappings]
    assert_equal [{ "name" => "ActionDispatch::IntegrationTest", "superclass" => nil }], report[:warden_classes]
    assert_equal %w[StampsControllerTest Parcels::LabelsControllerTest], report[:controller_classes].map { _1["name"] }
    assert_equal 3, report[:assumptions].size
  end

  def test_no_mapping_and_no_helper_adds_nothing
    seen = DeviseCase::SEEN.merge("mappings" => [])
    assert_equal [DeviseCase::BEFORE, { unresolved: "no Devise mapping or test helper" }],
      run_on(routes: nil, files: {}, seen:)
  end

  def test_no_conformance_adds_nothing
    assert_equal [DeviseCase::BEFORE, { unresolved: "no conformance ran" }],
      written("devise", text: DeviseCase::BEFORE, files: DeviseCase::FILES)
  end

  def test_a_bundle_with_no_devise_adds_nothing
    reason = "the bundle holds no devise-0.0.0"
    assert_equal [DeviseCase::BEFORE, { unresolved: reason }],
      written("devise", text: DeviseCase::BEFORE, files: DeviseCase::FILES, observations: { unresolved: reason })
  end

  # The form compares what the conformance answered with this run's
  # question, so routes that changed after the conformance ran stop it.
  def test_a_conformance_on_other_routes_stops_the_run
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config/routes.rb"), DeviseCase::ROUTES)
      contract = Contracts::Devise
      observations = Contracts::ContractCase.standing(contract, SOURCES) { contract.plan("", nil, root) }
        .merge(asked: { "config/routes.rb" => [] }, seen: DeviseCase::SEEN)
      error = assert_raises(RuntimeError) do
        written("devise", text: DeviseCase::BEFORE, files: DeviseCase::FILES, root:, sources: SOURCES, observations:)
      end
      assert_includes error.message, "another question"
    end
  end

  def test_what_the_conformance_saw_is_held_to_the_locked_bodies
    other = DeviseCase::MAPPING.merge("missing" => "User")
    assert_raises(RuntimeError) { run_on(seen: DeviseCase::SEEN.merge("mappings" => [other])) }
    assert_raises(RuntimeError) { run_on(seen: DeviseCase::SEEN.merge("sign_in_without_resource" => "accepted")) }
    assert_raises(RuntimeError) { run_on(seen: DeviseCase::SEEN.merge("login_as_without_user" => "accepted")) }
    # Mappings that are not the routes' own.
    assert_raises(RuntimeError) { run_on(seen: DeviseCase::SEEN.merge("mappings" => [DeviseCase::MAPPING.merge("resource" => "admins")])) }
  end

  def test_literal_devise_for_is_read_and_a_namespace_is_not
    routes = <<~RUBY
      Rails.application.routes.draw do
        devise_for :users, skip: [:registration],
          controllers: {omniauth_callbacks: "users/omniauth_callbacks"}
        namespace :admin do
          devise_for :accounts
        end
        if false
          devise_for :people
        end
      end
    RUBY
    contract = Contracts::Devise
    assert_equal [{ "resource" => "users", "class_name" => nil, "singular" => nil }], contract.mappings(routes)
    named = "Rails.application.routes.draw do\n  devise_for :accounts, class_name: \"Admin\", singular: :manager\nend\n"
    assert_equal [{ "resource" => "accounts", "class_name" => "Admin", "singular" => "manager" }], contract.mappings(named)
    assert_empty contract.mappings("devise_for users\n")
  end

  def test_includes_are_read_only_from_the_class_body
    nested = <<~RUBY
      class StampsControllerTest < ActionController::TestCase
        include Devise::Test::ControllerHelpers
      end
      class ActionController::TestCase
        def around
          include Devise::Test::ControllerHelpers
        end
      end
    RUBY
    assert_equal [{ "name" => "StampsControllerTest", "superclass" => "ActionController::TestCase" }],
      Contracts::Devise.classes_including(nested, Contracts::Devise::CONTROLLER_HELPERS)
  end

  # The probe runs at the end of the pipeline on the signatures after the
  # contract. These are the made-up ones above, with the test case class
  # that a run declares before the contract.
  def test_the_examples_hold_on_the_written_signatures
    require_relative "../../../../application/portable"
    _, report = run_on
    before = "module ::ActionController\nend\nclass ::ActionController::TestCase\nend\nclass ::User\nend\n"
    assert_equal 4, Contracts::Devise.probe(before + DeviseCase::WRITTEN, report.merge(written: true))
  end
end

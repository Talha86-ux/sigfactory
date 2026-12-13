# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_routes"

class PortableRoutesTest < Minitest::Test
  MODELS = [{ owner: "Repo" }, { owner: "User" }].freeze

  def test_a_model_file_replaces_to_param_for_its_own_model
    text = "require \"yard\"\nclass Repo < ActiveRecord::Base\n  def to_param\n    full_name\n  end\nend\n"
    assert_equal "Repo", PortableRoutes.sole_model("app/models/repo.rb", text, MODELS)
  end

  def test_a_shared_file_reaches_any_model
    concern = "module Named\n  def to_param = name\nend\n"
    assert_nil PortableRoutes.sole_model("app/models/concerns/named.rb", concern, MODELS)
    assert_nil PortableRoutes.sole_model("app/models/named.rb", concern, MODELS)
    assert_nil PortableRoutes.sole_model("lib/patch.rb", "class Repo\n  def id = 1\nend\n", MODELS)
    two = "class Repo\n  def to_param = 'a'\nend\nclass User\nend\n"
    assert_nil PortableRoutes.sole_model("app/models/repo.rb", two, MODELS)
  end

  def test_untyped_helpers_hold_the_url_forms_and_the_routes_left_untyped
    observation = { "paths" => [{ "name" => "root_path" }], "unresolved_helpers" => { "repo_path" => "path segment constraint" } }
    assert_equal %w[root_url repo_path repo_url], PortableRoutes.untyped_helpers(observation, [{ "name" => "root_path" }])
  end
end

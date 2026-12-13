# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_missing_delegation"

class PortableMissingDelegationTest < Minitest::Test
  def declaration(source)
    PortableMissingDelegation.declaration(PortableSchema.parse(source).first)
  end

  def test_recognizes_literal_target_and_nil_policy
    assert_equal({ reader: "record", allow_nil: false }, declaration("delegate_missing_to :record"))
    assert_equal({ reader: "record", allow_nil: true, explicit_nil_policy: true },
      declaration("delegate_missing_to :record, allow_nil: true"))
    assert_nil declaration("delegate_missing_to target")
    assert_nil declaration("delegate_missing_to :record, allow_nil: setting")
  end

  def test_local_names_keep_precedence_and_allow_nil_changes_normal_return
    groups = PortableSchema.model_nodes("app/models/example.rb" => <<~RUBY)
      class Owner < ApplicationRecord
        belongs_to :target
        delegate_missing_to :target, allow_nil: true
        def label = "local"
      end
      class Target < ApplicationRecord
      end
    RUBY
    owner = { owner: "Owner", columns: [{ name: "id" }], associations: [{ name: "target" }] }
    target = { name: "Target", pluck_types: { "id" => "::Integer?", "label" => "::String", "status" => "::String" } }
    result = PortableMissingDelegation.forwarded_types(owner, target, groups, [], true)
    assert_equal({ "status" => "(::String)?" }, result)
  end
end

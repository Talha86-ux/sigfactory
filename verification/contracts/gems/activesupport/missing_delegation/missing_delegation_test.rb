# frozen_string_literal: true

# What the contract writes on made-up parcel models: a parcel that hands
# what it lacks to its crate answers the crate's column readers it does
# not define itself; a label whose owner is polymorphic gets the
# declaration alone; and nothing is written when no conformance ran.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "missing_delegation"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class MissingDelegationTest < Minitest::Test
  include Contracts::ContractCase

  FILES = {
    "app/models/parcel.rb" => <<~RUBY,
      class Parcel < ApplicationRecord
        belongs_to :crate
        delegate_missing_to :crate

        def weight = 1
      end
    RUBY
    "app/models/crate.rb" => "class Crate < ApplicationRecord\nend\n",
    "app/models/label.rb" => <<~RUBY
      class Label < ApplicationRecord
        belongs_to :owner, polymorphic: true
        delegate_missing_to :owner, allow_nil: true
      end
    RUBY
  }.freeze

  SCHEMA = [
    { owner: "Parcel", columns: [{ name: "id" }, { name: "crate_id" }],
      associations: [{ kind: :belongs_to, name: "crate", target: "Crate", type: "::Crate?" }] },
    { owner: "Crate", columns: [{ name: "id" }, { name: "dock" }, { name: "weight" }], associations: [] },
    { owner: "Label", columns: [{ name: "id" }],
      associations: [{ kind: :belongs_to, name: "owner", polymorphic: true, type: "untyped" }] }
  ].freeze

  QUERIES = { models: [{ name: "Crate", pluck_types: { "id" => "::Integer?", "dock" => "::String?", "weight" => "::Integer?", "save" => "bool" } }] }.freeze

  TEXT = "class ::Crate\n  def dock: () -> ::String?\n  def weight: () -> ::Integer?\nend\nclass ::Parcel\nend\nclass ::Label\nend\n"

  def written_for(seen = { reserved: %w[save] }) =
    written("missing_delegation", text: TEXT, files: FILES, report: { models: SCHEMA, model_queries: QUERIES }, sources: {}, seen:)

  def test_a_parcel_answers_the_readers_of_its_crate_that_it_does_not_define
    text, report = written_for
    assert_equal TEXT + <<~RBS, text
      class ::Parcel
        def self.delegate_missing_to: (:crate) -> void
        def dock: () -> ::String?
      end
      class ::Label
        def self.delegate_missing_to: (:owner, allow_nil: true) -> void
      end
    RBS
    assert_equal ["open polymorphic target"], report.fetch(:rows).filter_map { _1[:reason] }
    # The checker reads the crate's dock through the parcel, and refuses
    # another type for it.
    assert_equal 1, Contracts::MissingDelegation.probe("module ::ActiveSupport\nend\n" + text, report)
  end

  def test_a_method_that_the_base_classes_answer_is_not_forwarded
    text, = written_for({ reserved: %w[save dock] })
    refute_includes text.delete_prefix(TEXT), "def dock"
  end

  def test_nothing_is_written_when_no_conformance_ran
    text, report = written("missing_delegation", text: TEXT, files: FILES, report: { models: SCHEMA, model_queries: QUERIES })
    assert_equal TEXT, text
    refute report[:written]
  end

  def declaration(source)
    Contracts::MissingDelegation.declaration(PortableSchema.parse(source).first)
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
    result = Contracts::MissingDelegation.forwarded_types(owner, target, groups, [], true)
    assert_equal({ "status" => "(::String)?" }, result)
  end
end

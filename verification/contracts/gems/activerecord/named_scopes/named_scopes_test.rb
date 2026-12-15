# frozen_string_literal: true

# What the contract writes for a made-up model with each kind of scope:
# the bytes that the stage before the folder wrote for it, the note on the
# line of an extension block, the certificate, and the scopes it does not
# read.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "named_scopes"

class NamedScopesTest < Minitest::Test
  include Contracts::ContractCase

  NamedScopes = Contracts::NamedScopes
  PATH = "app/models/parcel.rb"
  PARCEL = <<~RUBY
    class Parcel < ApplicationRecord
      scope :heavy, -> { order(:weight) }
      scope :for_owner, ->(owner) { where(owner:) }
      scope :unsent, -> { where(sent_at: nil) } do
        def newest = order(sent_at: :desc)
      end
      scope :stamped, -> { where.not(stamp: nil) }
    end
  RUBY
  BASE = <<~RBS
    class ::Parcel < ::ApplicationRecord
    end
    interface ::Parcel::_Query
      def where: (sent_at: ::Time?) -> ::Parcel::_Query
        | () -> ::Parcel::_WhereChain
        | (::String) -> ::Parcel::_Query
        | (untyped) -> ::Parcel::_Query
      def order: (untyped) -> ::Parcel::_Query
      def limit: (::Integer) -> ::Parcel::_Query
      def includes: (untyped) -> ::Parcel::_Query
      def count: () -> ::Integer
    end
    interface ::Parcel::_WhereChain
      def not: (sent_at: nil) -> ::Parcel::_Query
        | (stamp: nil) -> ::Parcel::_Query
        | ({ shelves: ::Shelf::query_attributes }) -> ::Parcel::_Query
    end
  RBS
  MODELS = [{ name: "Parcel", query_types: { "sent_at" => "::Time?", "stamp" => "::String?" }, order_columns: ["sent_at"] }].freeze
  OBSERVATION = { "scope" => { "scoped" => true }, "reserved_relation_methods" => %w[where order] }.freeze
  # What the stage wrote for PARCEL before it moved into this folder.
  WRITTEN = <<~RBS
    class ::Parcel < ::ApplicationRecord
      def self.scope: (:heavy, ^() [self: ::Parcel::_Query] -> ::Parcel::_Query) -> void
        | (:for_owner, ^(untyped) [self: ::Parcel::_Query] -> ::Parcel::_Query) -> void
        | (:unsent, ^() [self: ::Parcel::_Query] -> ::Parcel::_Query) { () [self: singleton(::Parcel::UnsentExtension)] -> void } -> void
        | (:stamped, ^() [self: ::Parcel::_Query] -> ::Parcel::_Query) -> void
      def self.heavy: () -> ::Parcel::_Query
      def self.for_owner: (untyped) -> ::Parcel::_Query
      def self.unsent: () -> ::Parcel::_UnsentScope
      def self.stamped: () -> ::Parcel::_StampedScope
    end
    interface ::Parcel::_Query
      def heavy: () -> ::Parcel::_Query
      def for_owner: (untyped) -> ::Parcel::_Query
      def where: (sent_at: ::Time?) -> ::Parcel::_Query
        | () -> ::Parcel::_WhereChain
        | (::String) -> ::Parcel::_Query
        | (untyped) -> ::Parcel::_Query
      def order: (untyped) -> ::Parcel::_Query
      def limit: (::Integer) -> ::Parcel::_Query
      def includes: (untyped) -> ::Parcel::_Query
      def count: () -> ::Integer
    end
    interface ::Parcel::_WhereChain
      def not: (sent_at: nil) -> ::Parcel::_Query
        | (stamp: nil) -> ::Parcel::_Query
        | ({ shelves: ::Shelf::query_attributes }) -> ::Parcel::_Query
    end
    module ::Parcel::UnsentExtension : ::Parcel::_Query
      def newest: () -> ::Parcel::_Query
    end
    interface ::Parcel::_UnsentScope
      def where: (sent_at: ::Time?) -> ::Parcel::_UnsentScope
        | () -> ::Parcel::_UnsentScopeWhereChain
        | (::String) -> ::Parcel::_UnsentScope
        | (untyped) -> ::Parcel::_UnsentScope
      def order: (untyped) -> ::Parcel::_UnsentScope
      def limit: (::Integer) -> ::Parcel::_UnsentScope
      def includes: (untyped) -> ::Parcel::_UnsentScope
      def count: () -> ::Integer
      def newest: () -> ::Parcel::_UnsentScope
    end
    interface ::Parcel::_UnsentScopeWhereChain
      def not: (sent_at: nil) -> ::Parcel::_UnsentScope
        | (stamp: nil) -> ::Parcel::_UnsentScope
        | ({ shelves: ::Shelf::query_attributes }) -> ::Parcel::_UnsentScope
    end
    interface ::Parcel::_StampedScope
      def where: (sent_at: ::Time?) -> ::Parcel::_StampedScope
        | () -> ::Parcel::_StampedScopeWhereChain
        | (::String) -> ::Parcel::_StampedScope
        | (untyped) -> ::Parcel::_StampedScope
      def order: (untyped) -> ::Parcel::_StampedScope
      def limit: (::Integer) -> ::Parcel::_StampedScope
      def includes: (untyped) -> ::Parcel::_StampedScope
      def count: () -> ::Integer
    end
    interface ::Parcel::_StampedScopeWhereChain
      def not: (sent_at: nil) -> ::Parcel::_StampedScope
        | (stamp: nil) -> ::Parcel::_StampedScope
        | ({ shelves: ::Shelf::query_attributes }) -> ::Parcel::_StampedScope
    end
  RBS
  NOTED = <<~RUBY
    class Parcel < ApplicationRecord
      scope :heavy, -> { order(:weight) }
      scope :for_owner, ->(owner) { where(owner:) }
      scope :unsent, -> { where(sent_at: nil) } do # @implements ::Parcel::UnsentExtension
        def newest = order(sent_at: :desc)
      end
      scope :stamped, -> { where.not(stamp: nil) }
    end
  RUBY

  def write_parcel(source = PARCEL, observation: OBSERVATION)
    files = { PATH => source }
    written("named_scopes", text: BASE, files:, checked: files, report: { model_queries: { models: MODELS, observation: } }, sources: {})
  end

  def test_writes_the_bytes_of_the_stage_and_notes_the_extension_block
    text, report = write_parcel
    assert_equal WRITTEN, text
    assert_equal NOTED, Contracts.annotated({ PATH => PARCEL }, report.fetch(:annotations)).fetch(PATH)
    assert_equal %w[heavy for_owner unsent stamped], report.fetch(:rows).map { _1.fetch(:name) }
  end

  def test_certificate_holds_and_fails_without_the_narrowed_reader
    _, report = write_parcel
    seen = report.except(:written).merge(scope: NamedScopes::OBSERVED)
    ok, printed = certified("named_scopes", report: seen, signatures: WRITTEN)
    assert ok, printed
    changed = WRITTEN.sub("shelves: ::Shelf::query_attributes }) -> ::Parcel::_UnsentScope", "bins: ::Shelf::query_attributes }) -> ::Parcel::_UnsentScope")
    assert_raises(RuntimeError) { certified("named_scopes", report: seen, signatures: changed) }
    broken = WRITTEN.sub("  def self.unsent: () -> ::Parcel::_UnsentScope\n", "  def self.unsent: () -> ::Parcel::_Query\n")
    assert_raises(RuntimeError) { certified("named_scopes", report: seen, signatures: broken) }
  end

  # A model with one scope the contract does not read gets none of its
  # scopes; a run where the model queries saw no scope writes nothing.
  def test_writes_nothing_for_a_scope_it_does_not_read_or_without_the_scope_facts
    text, report = write_parcel(PARCEL.sub("  scope :stamped", "  scope :dynamic, -> { where(sent_at: Time.now) }, if: true\n  scope :stamped"))
    assert_equal BASE, text
    assert_empty report.fetch(:rows)
    text, report = write_parcel(observation: { "reserved_relation_methods" => [] })
    assert_equal BASE, text
    assert_empty report.fetch(:rows)
  end

  def test_an_extension_block_on_a_line_that_ends_in_a_comment_is_not_read
    text, report = write_parcel(PARCEL.sub("where(sent_at: nil) } do", "where(sent_at: nil) } do # parcels\n   "))
    assert_equal BASE, text
    assert_empty report.fetch(:rows)
  end

  # Active Support runs a concern's `included do` on the class that
  # includes it: with one such model, its scopes are that model's, noted
  # in the concern's file; with two, they are no one model's.
  def test_a_concern_that_one_model_alone_includes_gives_it_its_scopes
    concern = <<~RUBY
      module Parcel::Tracked
        extend ActiveSupport::Concern

        included do
          scope :tracked, -> { where.not(stamp: nil) }
          scope :unsent_tracked, -> { where(sent_at: nil) } do
            def newest = order(sent_at: :desc)
          end
        end
      end
    RUBY
    host = PARCEL.sub("class Parcel < ApplicationRecord\n", "class Parcel < ApplicationRecord\n  include Tracked\n")
    files = { PATH => host, "app/models/parcel/tracked.rb" => concern }
    text, report = written("named_scopes", text: BASE, files:, checked: files,
      report: { model_queries: { models: MODELS, observation: OBSERVATION } }, sources: {}, parts: [:included])
    assert_equal %w[heavy for_owner unsent stamped tracked unsent_tracked], report.fetch(:rows).map { _1.fetch(:name) }
    assert_includes text, "    | (:tracked, ^() [self: ::Parcel::_Query] -> ::Parcel::_Query) -> void\n"
    assert_includes text, "  def self.tracked: () -> ::Parcel::_TrackedScope\n"
    assert_includes text, "  def self.unsent_tracked: () -> ::Parcel::_UnsentTrackedScope\n"
    noted = Contracts.annotated(files, report.fetch(:annotations)).fetch("app/models/parcel/tracked.rb")
    assert_includes noted, "where(sent_at: nil) } do # @implements ::Parcel::UnsentTrackedExtension\n"

    shared = files.merge("app/models/crate.rb" => "class Crate < ApplicationRecord\n  include Parcel::Tracked\nend\n")
    models = MODELS + [{ name: "Crate", query_types: {}, order_columns: [] }]
    text, report = written("named_scopes", text: BASE + "class ::Crate < ::ApplicationRecord\nend\n", files: shared, checked: shared,
      report: { model_queries: { models:, observation: OBSERVATION } }, sources: {}, parts: [:included])
    assert_equal %w[heavy for_owner unsent stamped], report.fetch(:rows).map { _1.fetch(:name) }
    refute_includes text, "tracked"

    # Without the Active Support line, the concern's scopes are not read,
    # and the host's own are typed all or none as before.
    text, report = written("named_scopes", text: BASE, files:, checked: files,
      report: { model_queries: { models: MODELS, observation: OBSERVATION } }, sources: {}, parts: [])
    assert_equal %w[heavy for_owner unsent stamped], report.fetch(:rows).map { _1.fetch(:name) }
    refute_includes text, "tracked"
  end

  def test_scope_shapes
    parsed = lambda do |body, reserved = []|
      call = PortableSchema.parse(body).first
      NamedScopes.scope(call, "Parcel", { "sent_at" => "::Time?", "owner" => "::Owner?" }, ["sent_at"], reserved)
    end
    row = parsed.("scope :sent, -> { where.not(sent_at: nil) } do\n  def newest = order(sent_at: :desc)\nend")
    assert_equal({ operation: "where.not", fields: ["sent_at"] }, row.fetch(:filter))
    assert_equal [{ name: "newest", order: { "sent_at" => "desc" }, line: 2 }], row.fetch(:methods)
    # A body no filter reads is a plain scope; the checker holds it to the query.
    assert_equal [true, 0], parsed.("scope :sent, -> { nil }").values_at(:plain, :arity)
    assert_nil parsed.("scope :sent, -> { where.not(sent_at: nil) }", ["sent"])
    assert_nil parsed.("scope :sent, -> { where.not(sent_at: nil) } do\n  def newest = order(owner: :desc)\nend")
    assert_nil parsed.("scope :sent, -> { where.not(sent_at: nil) } do\n  def where = order(sent_at: :desc)\nend", ["where"])
  end
end

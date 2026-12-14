# frozen_string_literal: true

# What the contract writes for a made-up stamped concern with two hosts
# and a single-table subclass: the concern's module and interfaces, each
# host's scope, the subclass's narrowed query, and the note at the end of
# its `class_methods do` line; and the concerns it leaves alone.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "concerns"

class ConcernsTest < Minitest::Test
  include Contracts::ContractCase

  FILES = {
    "app/models/concerns/stamped.rb" => <<~'R',
      module Stamped
        extend ActiveSupport::Concern
        included do
          scope :newest_first, -> { order(id: :desc) }
        end
        class_methods do
          def stamp_prefix = model_name.human
        end
        def stamp = "#{self.class.stamp_prefix} #{id}"
      end
    R
    "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\n  primary_abstract_class\nend\n",
    "app/models/crate.rb" => "class Crate < ApplicationRecord\n  include Stamped\nend\n",
    "app/models/gift_crate.rb" => "class GiftCrate < Crate\nend\n",
    "app/models/keeper.rb" => "class Keeper < ApplicationRecord\n  include Stamped\nend\n"
  }.freeze
  MODELS = [
    { name: "Crate", pluck_types: { "id" => "::Integer?" }, order_columns: ["id"], sti_column: true },
    { name: "Keeper", pluck_types: { "id" => "::Keeper::Id?" }, order_columns: ["id"], sti_column: false }
  ].freeze
  SIGNATURE = <<~RBS
    class ::Crate
    end
    class ::GiftCrate < ::Crate
    end
    class ::Keeper
    end
    interface ::Crate::_Query
      def where: (::Crate::query_attributes) -> ::Crate::_Query
               | () -> ::Crate::_WhereChain
      def order: (*untyped) -> ::Crate::_Query
      def limit: (::Integer) -> ::Crate::_Query
      def includes: (*untyped) -> ::Crate::_Query
      def first!: () -> ::Crate
      def count: () -> ::Integer
    end
    interface ::Crate::_WhereChain
      def not: (::Crate::query_attributes) -> ::Crate::_Query
    end
  RBS
  SEEN = { class_methods: true, instance_methods: true, scopes: true, unrelated: false, translation: "Array", interpolation: "String",
    reserved_scope_names: ["all"],
    inherited_scope: Contracts::Concerns::INHERITED }.freeze

  # The bytes that the stage gave before it moved into this folder.
  WRITTEN = <<~'RBS'
    module ::ActiveSupport::Concern
    end
    interface ::Stamped::_Record
      def id: () -> (::Integer? | ::Keeper::Id?)
      def class: () -> ::Stamped::_Class
    end
    interface ::Stamped::_Class
      def stamp_prefix: () -> top
      def model_name: () -> ::Stamped::_Name
    end
    interface ::Stamped::_Name
      def human: () -> top
    end
    interface ::Stamped::_Scope
      def order: (id: :desc) -> ::Stamped::_Scope
    end
    interface ::Stamped::_Install
      def scope: (:newest_first, ^() [self: ::Stamped::_Scope] -> ::Stamped::_Scope) -> void
    end
    module ::Stamped : ::Stamped::_Record
      extend ::ActiveSupport::Concern
      def self.included: () { () [self: ::Stamped::_Install] -> void } -> void
      def self.class_methods: () { () [self: singleton(::Stamped::ClassMethods)] -> void } -> void
      def stamp: () -> ::String
    end
    module ::Stamped::ClassMethods : ::Stamped::_Class
      def stamp_prefix: () -> top
    end
    class ::Crate
      include ::Stamped
      extend ::Stamped::ClassMethods
      def self.model_name: () -> ::Stamped::_Name
      def self.newest_first: () -> ::Crate::_Query
    end
    class ::Keeper
      include ::Stamped
      extend ::Stamped::ClassMethods
      def self.model_name: () -> ::Stamped::_Name
      def self.newest_first: () -> ::Keeper::_Query
    end
    class ::GiftCrate < ::Crate
      def self.newest_first: () -> ::GiftCrate::_Query
    end
    interface ::GiftCrate::_Query
      def where: (::Crate::query_attributes) -> ::GiftCrate::_Query
        | () -> ::GiftCrate::_WhereChain
      def order: (*untyped) -> ::GiftCrate::_Query
      def limit: (::Integer) -> ::GiftCrate::_Query
      def includes: (*untyped) -> ::GiftCrate::_Query
      def first!: () -> ::GiftCrate
      def count: () -> ::Integer
    end
    interface ::GiftCrate::_WhereChain
      def not: (::Crate::query_attributes) -> ::GiftCrate::_Query
    end
  RBS

  def run_on(files = FILES, parts: [:single_table], seen: SEEN, models: MODELS)
    text, report = written("concerns", text: SIGNATURE, files:, checked: files, report: { model_queries: { models: } },
      sources: {}, parts:, seen:)
    [text.delete_prefix(SIGNATURE), Contracts.annotated(files, report.fetch(:annotations, [])), report]
  end

  def test_the_signatures_and_the_note_are_those_of_the_stage
    text, checked, = run_on
    assert_equal WRITTEN, text
    assert_equal FILES.fetch("app/models/concerns/stamped.rb").sub("class_methods do\n", "class_methods do # @implements ::Stamped::ClassMethods\n"),
      checked.fetch("app/models/concerns/stamped.rb")
  end

  # A concern that one model alone includes: a class method whose body is
  # a scope reader of that model, or one method of what the reader gives,
  # takes that type on the model's singleton. Any other body, and a
  # concern of two models, stays as the pipeline declares it.
  def test_a_class_method_of_a_concern_that_one_model_includes_takes_the_type_of_its_body
    shelved = <<~'R'
      module Crate::Shelved
        extend ActiveSupport::Concern
        class_methods do
          def shelved_all = shelved
          def shelved_count = shelved.count
          def shelved_first = shelved.first!.then { _1 }
          def shelved_limit = shelved.limit(1)
        end
      end
    R
    files = FILES.merge("app/models/crate/shelved.rb" => shelved,
      "app/models/crate.rb" => "class Crate < ApplicationRecord\n  include Stamped\n  include Shelved\nend\n")
    signature = SIGNATURE.sub("class ::Crate\nend\n", "class ::Crate\n  def self.shelved: () -> ::Crate::_Query\nend\n")
    text, report = written("concerns", text: signature, files:, checked: files, report: { model_queries: { models: MODELS } },
      sources: {}, parts: [:single_table], seen: SEEN)
    assert_includes text, "class ::Crate\n  def self.shelved_all: () -> ::Crate::_Query\nend\nclass ::Crate\n  def self.shelved_count: () -> ::Integer\nend\n"
    assert_equal %w[shelved_all shelved_count], report.fetch(:class_methods).map { _1.fetch(:name) }

    shared = files.merge("app/models/keeper.rb" => "class Keeper < ApplicationRecord\n  include Stamped\n  include Crate::Shelved\nend\n")
    _, report = written("concerns", text: signature, files: shared, checked: shared, report: { model_queries: { models: MODELS } },
      sources: {}, parts: [:single_table], seen: SEEN)
    assert_empty report.fetch(:class_methods)
  end

  def test_without_the_single_table_lines_the_subclass_keeps_the_parent_query
    text, = run_on(parts: [], seen: SEEN.except(:inherited_scope))
    assert_includes text, "class ::GiftCrate < ::Crate\nend\n"
    refute_includes text, "::GiftCrate::_Query"
  end

  def test_a_reserved_scope_name_leaves_the_concern_alone
    text, checked, report = run_on(seen: SEEN.merge(reserved_scope_names: ["newest_first"]))
    assert_equal "", text
    assert_equal FILES, checked
    assert_equal [], report.fetch(:rows)
  end

  def test_extracts_the_concern
    row = Contracts::Concerns.concern(PortableSchema.parse(FILES.fetch("app/models/concerns/stamped.rb")).first)
    assert_equal({ scope: "newest_first", order: "id", direction: "desc", prefix: "stamp_prefix",
      instance: "stamp", reader: "id", line: 6 }, row)
  end

  def test_rejects_unsupported_macro_or_interpolation
    source = FILES.fetch("app/models/concerns/stamped.rb")
    assert_nil Contracts::Concerns.concern(PortableSchema.parse(source.sub("id: :desc", "id: direction")).first)
    assert_nil Contracts::Concerns.concern(PortableSchema.parse(source.sub('#{id}', '#{id.to_s}')).first)
  end

  def test_every_literal_host_must_supply_the_reader
    _, _, report = run_on(FILES.merge("app/models/unknown.rb" => "class Unknown\n  include ::Stamped\nend\n"))
    assert_equal [], report.fetch(:rows)
  end

  def test_the_narrowed_query_needs_the_standard_discriminator
    changed = FILES.merge("app/models/application_record.rb" =>
      "class ApplicationRecord < ActiveRecord::Base\n  primary_abstract_class\n  self.inheritance_column = :kind\nend\n")
    text, = run_on(changed)
    refute_includes text, "::GiftCrate::_Query"
    no_column = MODELS.map { _1[:name] == "Crate" ? _1.merge(sti_column: false) : _1 }
    refute_includes run_on(models: no_column).first, "::GiftCrate::_Query"
  end

  def test_a_scope_that_the_conformance_saw_go_wrong_stops_the_run
    error = assert_raises(RuntimeError) { run_on(seen: SEEN.merge(scopes: false)) }
    assert_includes error.message, "scopes"
  end
end

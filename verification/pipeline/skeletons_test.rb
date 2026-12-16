# frozen_string_literal: true

# Declare a plain class only where its source settles every method it has.
require "minitest/autorun"
require_relative "skeletons"

class SkeletonsTest < Minitest::Test
  def render(files, text = "")
    Pipeline::Skeletons.render(files, text)
  end

  def test_plain_classes_and_their_nested_constants
    rbs, report = render({ "app/models/box.rb" => <<~RUBY })
      module Shelf
        class Box
          KINDS = [SMALL = "small"]
          attr_reader :size
          def initialize(size, label: nil) = @size = size
          def self.open(*names) = names
        end
      end
    RUBY
    assert_equal 2, report[:declared]
    assert_includes rbs, "class ::Shelf::Box\n  KINDS: untyped\n  SMALL: untyped\n"
    assert_includes rbs, "def initialize: (untyped size, ?label: untyped) ?{ (?) -> untyped } -> void"
    assert_includes rbs, "def self.open: (*untyped names) ?{ (?) -> untyped } -> untyped"
  end

  def test_a_gem_base_class_and_parslet_rules
    rbs, report = Pipeline::Skeletons.render({ "app/models/query_parser.rb" => <<~RUBY, "lib/chart.rb" => <<~CHART }, "", ["Parslet::Parser", "Plot::Chart"])
      class QueryParser < Parslet::Parser
        rule(:space) { match('\\s').repeat(1) }
        rule(:word) { space.maybe >> str("x") }
        root :word
      end
    RUBY
      class Chart < Plot::Chart
        def draw = 1
      end
    CHART
    assert_equal 2, report[:declared]
    assert_includes rbs, "class ::QueryParser < ::Parslet::Parser\n"
    assert_includes rbs, "  def space: () -> untyped\n  def word: () -> untyped\n"
    assert_includes rbs, "  def self.rule: (::Symbol) { () [self: ::QueryParser] -> untyped } -> untyped\n"
    assert_includes rbs, "class ::Chart < ::Plot::Chart\n"
    refute_includes rbs, "class ::Plot::Chart\n"
  end

  def test_singleton_class_bodies_and_modules_that_extend_themselves
    rbs, report = render({ "app/models/stamp.rb" => <<~RUBY, "app/models/ink.rb" => <<~INK })
      class Stamp
        class << self
          def build(text) = new
          private
            def reset = nil
        end
      end
    RUBY
      module Ink
        extend self
        def color = "blue"
      end
    INK
    assert_equal 2, report[:declared]
    assert_includes rbs, "def self.build: "
    assert_includes rbs, "module ::Ink\n  extend ::Ink\n  def color: "
  end

  def test_class_attributes_define_their_readers_and_writers
    rbs, = render({ "app/models/feed.rb" => <<~RUBY })
      class Feed
        mattr_accessor :client, default: nil
        cattr_reader :limit, instance_reader: false
      end
    RUBY
    %w[self.client: self.client=: client: client=: self.limit:].each { assert_includes rbs, "  def #{_1}" }
    refute_includes rbs, "  def limit:"
  end

  def test_mailers_answer_their_actions_on_the_class_and_take_library_helpers
    rbs, report = render({ "app/mailers/note_mailer.rb" => <<~RUBY, "app/mailers/base_mailer.rb" => "class BaseMailer < ActionMailer::Base\n  default from: \"shop@example.com\"\nend\n" },
      class NoteMailer < BaseMailer
        include ActionView::Helpers::DateHelper
        def remind(note, at: nil) = mail
        def self.remind = :custom

        private def sign = nil
      end
    RUBY
      "module ::ActionView\nend\nmodule ::ActionView::Helpers\nend\nmodule ::ActionView::Helpers::DateHelper\nend\n")
    assert_equal({}, report[:left])
    assert_includes rbs, "class ::ActionMailer::Base\nend\n"
    assert_includes rbs, "class ::NoteMailer < ::BaseMailer\n  include ::ActionView::Helpers::DateHelper\n"
    assert_equal 1, rbs.scan("def self.remind: ").size
    refute_includes rbs, "def self.sign"
    RBS::Parser.parse_signature(rbs)
  end

  # A library's controller that the signatures declare with a chain down to
  # ActionController::Base is a superclass a controller may inherit. A
  # value type they declare is not: its own contract declares the classes
  # that inherit it, later.
  def test_a_controller_inherits_a_declared_library_controller
    files = { "app/controllers/clerks/callbacks_controller.rb" => "class Clerks::CallbacksController < Parcel::CallbacksController\n  def ledger = 1\nend\n",
      "app/models/weight.rb" => "class Weight < Measure::Value\n  def cast(value) = value\nend\n" }
    text = "module ::ActionController\nend\nclass ::ActionController::Base\nend\nclass ::ApplicationController < ::ActionController::Base\nend\n" \
      "class ::ParcelController < ::ApplicationController\nend\nmodule ::Parcel\nend\nclass ::Parcel::CallbacksController < ::ParcelController\nend\n" \
      "module ::Measure\nend\nclass ::Measure::Value\nend\n"
    rbs, report = render(files, text)
    assert_includes rbs, "class ::Clerks::CallbacksController < ::Parcel::CallbacksController\n  def ledger: () ?{ (?) -> untyped } -> untyped\nend\n"
    refute_includes rbs, "Weight"
    assert_equal "superclass Measure::Value", report.fetch(:left).fetch("Weight")
    # With a link of the chain missing, the controller is none.
    _, report = render(files, text.sub("class ::ParcelController < ::ApplicationController\nend\n", ""))
    assert_equal "superclass Parcel::CallbacksController", report.fetch(:left).fetch("Clerks::CallbacksController")
  end

  def test_a_declared_class_takes_the_library_modules_its_body_includes
    rbs, = render({ "test/jobs/digest_job_test.rb" => "class DigestJobTest < ActiveJob::TestCase\n  include ActionMailer::TestHelper\n  include Shelf\nend\n" },
      "module ::ActionMailer\nend\nmodule ::ActionMailer::TestHelper\nend\nmodule ::Shelf\nend\nclass ::DigestJobTest\nend\n")
    assert_includes rbs, "class ::DigestJobTest\n  include ::ActionMailer::TestHelper\n  include ::Shelf\nend\n"
  end

  def test_library_macros_need_the_base_somewhere_above
    _, report = render({ "app/jobs/a.rb" => "class ApplicationJob < ActiveJob::Base\nend\n",
      "app/jobs/b.rb" => "class RepoJob < ApplicationJob\n  around_perform do |job, block|\n    block.call\n  end\nend\n",
      "app/jobs/c.rb" => "class Stray\n  queue_as :default\nend\n" })
    assert_equal({ "Stray" => "macro of ActiveJob::Base" }, report[:left])
  end

  def test_a_cable_connection_declares_its_base_inside_its_modules
    rbs, report = render({ "app/channels/application_cable/connection.rb" =>
      "module ApplicationCable\n  class Connection < ActionCable::Connection::Base\n    identified_by :current_user\n\n    def connect = nil\n  end\nend\n" })
    assert_empty report[:left]
    assert_includes rbs, "module ::ActionCable\nend\nmodule ::ActionCable::Connection\nend\nclass ::ActionCable::Connection::Base\nend\n"
    assert_includes rbs, "class ::ApplicationCable::Connection < ::ActionCable::Connection::Base\n"
  end

  def test_what_the_source_does_not_settle_stays_out
    _, report = render({
      "app/models/a.rb" => "class Dynamic\n  define_method(:x) { 1 }\nend\n",
      "app/models/b.rb" => "class Missing\n  def method_missing(name) = name\nend\n",
      "app/models/c.rb" => "class Library < Gem::Thing\nend\nclass Child < Library\nend\n",
      "app/models/d.rb" => "module Helper\n  def help = request\nend\n",
      "app/models/e.rb" => "class Failure < StandardError\nend\n"
    }, "class ::Declared\nend\n")
    assert_equal({ "Dynamic" => "a body Outline does not settle", "Missing" => "a body Outline does not settle",
                   "Library" => "superclass Gem::Thing", "Child" => "superclass Library",
                   "Helper" => "instance methods of a module" }, report[:left])
    assert_equal 1, report[:declared]
  end
  def test_defs_added_to_classes_other_contracts_declare
    rbs, report = render({ "app/models/item.rb" => "class Item < ApplicationRecord\n  def label = name\n  def name = super\nend\n",
                           "app/models/tag.rb" => "class Tag\n  def name = 1\nend\n" },
      "class ::Item\nend\ninterface ::Item::_Record\n  def name: () -> ::String\nend\nclass ::Tag[T]\nend\n")
    assert_equal 1, report[:added]
    assert_includes rbs, "class ::Item\n  def label: () ?{ (?) -> untyped } -> untyped\nend\n"
  end
  def test_a_helper_test_includes_the_helper_its_name_gives
    files = {
      "app/helpers/shelf_helper.rb" => "module ShelfHelper\n  def label(item) = item.to_s\nend\n",
      "app/models/shelving.rb" => "module Shelving\n  def stack = 1\nend\n",
      "test/helpers/shelf_helper_test.rb" => "class ShelfHelperTest < ActionView::TestCase\nend\n",
      "test/helpers/other_test.rb" => "class OtherTest < ActionView::TestCase\n  tests ShelfHelper\nend\n"
    }
    rbs, report = render(files, "class ::ShelfHelperTest\nend\nclass ::OtherTest\nend\n")
    assert_includes rbs, "module ::ShelfHelper\n  def label: (untyped item) ?{ (?) -> untyped } -> untyped\nend\n"
    assert_includes rbs, "class ::ShelfHelperTest\n  include ::ShelfHelper\nend\n"
    refute_includes rbs, "class ::OtherTest\n  include"
    assert_equal "instance methods of a module", report[:left]["Shelving"]
  end
  def test_a_top_level_def_is_a_private_method_of_object
    files = { "test/test_helper.rb" => "require \"x\"\ndef shelf_path(name, root: nil) = name\ndef puts(x) = x\nclass Shelf\nend\n" }
    rbs, = render(files, "")
    assert_includes rbs, "class ::Object\n  private def shelf_path: (untyped name, ?root: untyped) ?{ (?) -> untyped } -> untyped\nend\n"
    refute_includes rbs, "def puts"
  end
  # Where an earlier contract declares Object, the defs at the top of a file
  # still have one writer, and a def a reopened Object writes is not written
  # again: RBS refuses a method defined twice.
  def test_a_top_level_def_is_written_once_where_object_is_declared
    files = {
      "test/test_helper.rb" => "def shelf_path(name) = name\ndef puts(x) = x\n",
      "lib/core_ext.rb" => "class Object\n  def shelved? = true\nend\ndef shelved? = false\n"
    }
    ["", "class ::Object\nend\n"].each do |text|
      rbs, = render(files.merge("lib/memory.rb" => "def memory_path = 1\ndef warn(x) = x\n"), text)
      %w[shelf_path shelved? memory_path].each { assert_equal 1, rbs.scan(/def #{Regexp.escape(_1)}:/).size, rbs }
      refute_match(/def (puts|warn):/, rbs)
      env = RBS::Environment.from_loader(RBS::EnvironmentLoader.new)
      env.add_source(RBS::Source::RBS.new(*RBS::Parser.parse_signature(text + rbs)))
      RBS::DefinitionBuilder.new(env: env.resolve_type_names).build_instance(RBS::TypeName.parse("::Object"))
    end
  end
  def test_a_directory_with_no_file_of_its_own_is_an_implicit_module
    files = {
      "app/controllers/shelves/racks_controller.rb" => "class Shelves::RacksController\n  def index = 1\nend\n",
      "app/models/random/pick.rb" => "class Random::Pick\nend\n",
      "app/models/concerns/stocked/counting.rb" => "module Stocked::Counting\nend\n"
    }
    rbs, = render(files, "")
    assert_includes rbs, "module ::Shelves\nend\n"
    assert_includes rbs, "class ::Shelves::RacksController\n"
    assert_includes rbs, "module ::Stocked\nend\n"
    refute_includes rbs, "module ::Random\n"
    refute_includes rbs, "module ::Concerns"
  end
  def test_a_model_no_contract_declares_keeps_its_validations
    files = {
      "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\n  primary_abstract_class\nend\n",
      "app/models/counter.rb" => "class Counter < ApplicationRecord\n  self.primary_key = \"key\"\n  validates :key, presence: true\n  def self.get(key) = key\nend\n",
      "app/models/label.rb" => "class Label < Shelf\n  validates :name, presence: true\nend\n"
    }
    rbs, report = render(files, "class ::ApplicationRecord < ::ActiveRecord::Base\nend\nclass ::Shelf\nend\n")
    assert_includes rbs, "class ::Counter < ::ApplicationRecord\n  def self.get: (untyped key)"
    assert_equal "superclass Shelf", report[:left]["Label"]
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require "hegel"
require "tmpdir"
require_relative "own_results"

class OwnResultsTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_observations_distinguish_disabled_from_skipped_passes
    env = { "OTHER" => "private" }
    disabled = OwnResults.observations(true, env)
    assert_equal 4, disabled.size
    assert disabled.values.all? { _1 == { enabled: false, status: "disabled" } }
    disabled.each_key { |name| env["SIGFACTORY_#{name.upcase}"] = "true" }
    passes = OwnResults.observations(true, env)
    assert_equal [:rescue_exits], passes.select { |_, pass| pass[:enabled] }.keys
    refute_includes JSON.generate(passes), "private"

    disabled.each_key { |name| env["SIGFACTORY_#{name.upcase}"] = "1" }
    assert OwnResults.observations(true, env).values.all? { _1 == { enabled: true, status: "ran" } }
    pending = OwnResults.observations(false, env)
    %i[isolated_results rescue_exits].each do |name|
      assert_equal({ enabled: true, status: "not_converged" }, pending.fetch(name))
    end
    %i[self_results forward_results].each do |name|
      assert_equal "ran", pending.fetch(name)[:status]
    end
  end

  def test_each_untyped_receiver_counts_once_and_only_sends_name_a_method
    Hegel.test(test_cases: 50, seed: 7) do |tc|
      count = tc.draw(integers(min_value: 0, max_value: 50))
      site = ->(line) { { "start" => { "line" => line, "column" => 0 }, "end" => { "line" => line, "column" => 6 } } }
      calls = [site[1].merge("kind" => "typed", "method_decls" => ["::Shop#parcel"]),
               site[2].merge("kind" => "error"),
               site[3].merge("kind" => "untyped", "receiver_chain" => [{ "node" => "lvar" }])]
      count.times do |i|
        calls << site[i + 4].merge("kind" => "untyped", "receiver_chain" => [site[1].merge("node" => "send")])
      end
      document = { "files" => [{ "path" => "shop.rb", "calls" => calls }] }
      roots = OwnResults.untyped_roots(document, ".")
      assert_equal count + 2, OwnResults.untyped_calls(document)
      assert_equal count + 1, roots[:nodes].values.sum
      assert_equal count.zero? ? {} : { "::Shop#parcel" => count }, roots[:sends]
    end
  end

  def test_a_union_reads_back_as_rbs_and_untyped_swallows_it
    assert_equal "(::String | nil | (::Parcel & ::Parcel::_Unsaved))", OwnResults.union(["(::String | nil)", "::Parcel & ::Parcel::_Unsaved", "bot"])
    assert_equal "::String", OwnResults.union(["::String", "::String"])
    assert_equal "untyped", OwnResults.union(["::String", "untyped"])
  end

  def test_a_type_the_checker_prints_without_an_rbs_word_is_not_written
    assert OwnResults.writable?("::Array[::Parcel]")
    refute OwnResults.writable?("<% Steep::AST::Types::Logic::Not %>")
    refute OwnResults.writable?("::SigfactoryProbe")
    refute OwnResults.writable?("self")
    refute OwnResults.writable?("untyped")
  end

  def test_a_kind_leaves_out_the_names_and_says_when_the_type_holds_nil
    line = { "id" => "Ruby::NoMethod", "message" => "Type `(::Parcel | nil)` does not have method `weight`" }
    assert_equal "Ruby::NoMethod: Type `_` does not have method `_` (the type holds nil)", OwnResults::Report.kind(line)
    line = { "id" => "Ruby::NoMethod", "message" => "Type `::Parcel` does not have method `weight`" }
    assert_equal "Ruby::NoMethod: Type `_` does not have method `_`", OwnResults::Report.kind(line)
  end

  def test_the_difference_counts_lines_by_path_and_sentence_without_the_line
    line = ->(number, message) { { "path" => "app/models/parcel.rb", "line" => number, "id" => "Ruby::NoMethod", "message" => message } }
    came, went = OwnResults::Report.difference([line[3, "a"], line[4, "b"]], [line[5, "a"], line[6, "c"], line[7, "c"]])
    assert_equal [6, 7], came.map { _1["line"] }
    assert_equal [4], went.map { _1["line"] }
  end

  def test_an_action_reads_a_variable_after_a_callback_that_writes_it_on_every_path_that_goes_on
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p("#{root}/app/controllers")
      File.write("#{root}/app/controllers/application_controller.rb", <<~RUBY)
        class ApplicationController
          before_action :find_courier, except: [:index]

          private

          def find_courier
            @courier = Courier.find_by(id: params[:courier_id])
          end
        end
      RUBY
      File.write("#{root}/app/controllers/parcels_controller.rb", <<~RUBY)
        class ParcelsController < ApplicationController
          before_action :find_parcel, only: [:show, :update]

          def index
            @parcels = Parcel.all
            @parcels.size
          end

          def show = @parcel.weight
          def update = @parcel.weight
          def destroy = @parcel.weight
          def courier = @courier.name

          private

          def find_parcel
            if params[:id]
              @parcel = Parcel.find(params[:id])
            else
              redirect_to root_path
            end
          end

          def weigh = @parcel.weight
        end
      RUBY
      source = OwnResults::Source.new(root)
      controllers = OwnResults::Report::Controllers.new(root)
      ivars = { ["::ParcelsController", "@parcel"] => "(::Parcel | nil)", ["::ParcelsController", "@parcels"] => "(::Parcel::ActiveRecord_Relation | nil)",
                ["::ApplicationController", "@courier"] => "(::Courier | nil)" }
      rows = OwnResults::Report.controller_ivars(controllers, source, ivars).to_h { [_1[:name], _1[:reads]] }
      assert_equal [[:show, 1, "after before_action find_parcel"], [:update, 1, "after before_action find_parcel"],
                    [:destroy, 1, "not after such a before_action"], [:weigh, 1, "read in a private method"]], rows["@parcel"]
      assert_equal [[:index, 1, "read in the action that writes it"]], rows["@parcels"]
      assert_equal [["::ParcelsController#courier", 1, "after before_action find_courier"]], rows["@courier"]
      assert_equal ["find_parcel"], source.writers[["::ParcelsController", :instance, "@parcel"]].to_a
      refute source.in_initialize[["::ParcelsController", :instance, "@parcel"]]
    end
  end

  def test_only_the_value_of_a_literal_index_assignment_survives_regeneration
    original = ENV.delete("SIGFACTORY_INDEX_WRITE_VALUE")
    Dir.mktmpdir do |work|
      app = "#{work}/shop"
      FileUtils.mkdir_p(["#{app}/app", "#{app}/sig/sigfactory", "#{app}/sig/own_results"])
      File.write("#{app}/app/cart.rb", <<~RUBY)
        class Cart
          def write(box) = box[0] = "book"
          def explicit(box) = box.[]=(0, "book")
          def dynamic(box) = box[0] = box[1]
          def earlier(box)
            return box[1] if box[2]
            box[0] = "book"
          end
        end
      RUBY
      path = "#{app}/sig/sigfactory/cart.rbs"
      methods = %w[write explicit dynamic earlier].map { "  def #{_1}: (untyped box) -> untyped" }
      File.write(path, ["class ::Cart", *methods, "end"].join("\n") + "\n")
      runner = OwnResults.dup
      runner.define_singleton_method(:sh) { |*| ["", true] }
      file = { "path" => "app/cart.rb", "status" => "typed", "diagnostics" => [] }
      runner.define_singleton_method(:scarp) { |*, **| { "files" => [file] } }
      run = lambda do
        typed = {}
        runner.round(app, work, OwnResults::Source.new(app), typed, {}, 1)
        typed.transform_values(&:last)
      end
      assert_empty run.call
      ENV["SIGFACTORY_INDEX_WRITE_VALUE"] = "1"
      assert_equal({ "::Cart#write" => "::String" }, run.call)
      file["status"] = "unread"
      assert_empty run.call
    end
  ensure
    ENV["SIGFACTORY_INDEX_WRITE_VALUE"] = original
  end
end

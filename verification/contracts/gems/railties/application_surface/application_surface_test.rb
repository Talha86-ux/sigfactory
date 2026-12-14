# frozen_string_literal: true

# What the contract reads from an application's files, and what it writes
# for a made-up application with one string option and one route helper.
# The shop pipeline holds the bytes of a real run; these cases hold the
# parts of the rule that the shop does not reach.

require "minitest/autorun"
require "tmpdir"
require_relative "../../../contract_case"
require_relative "application_surface"

class ApplicationSurfaceTest < Minitest::Test
  include Contracts::ContractCase

  BOOT = "require_relative \"application\"\nRails.application.initialize!\n"
  APPLICATION = <<~RUBY
    module Parcel
      class Application < Rails::Application
        config.stamp_host = "stamps.example"
      end
    end
  RUBY
  FILES = {
    "app/models/stamp.rb" => "class Stamp\n  def host = Rails.application.config.stamp_host\nend\n",
    "app/services/stamp_link.rb" => "class StampLink\n  def self.host = Rails.application.config.stamp_host\n  def self.of(stamp) = Rails.application.routes.url_helpers.stamp_path(stamp)\nend\n"
  }.freeze
  PATHS = [{ "name" => "stamp_path", "required" => ["id"], "query_keys" => [], "format_segment" => true, "included" => false }].freeze
  SEEN = { "reserved_config" => %w[root], "library_methods" => { "rails" => %w[root], "application" => %w[credentials], "routes" => %w[draw], "url_helpers" => [] } }.freeze
  SOURCES = Contracts::ApplicationSurface.premises.flat_map { |gem, files| files.keys.map { [_1, { "gem" => "#{gem}-0.0.0", "sha256" => "0" * 64, "lines" => [1] }] } }.to_h.freeze
  BEFORE = "class ::StampLink\nend\n"

  def surface = Contracts::ApplicationSurface

  def boot(application) = surface.boot("config/application.rb" => application, "config/environment.rb" => BOOT)

  def run_on(application: APPLICATION, paths: PATHS, seen: SEEN, **rest)
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config/application.rb"), application)
      File.write(File.join(root, "config/environment.rb"), BOOT)
      written("application_surface", text: BEFORE, files: FILES, root: File.realpath(root),
        report: { contracts: { routes: { observation: { "paths" => paths } } } }, sources: SOURCES, seen:, **rest)
    end
  end

  def test_an_option_and_a_route_helper_are_written_with_their_forwarders
    text, report = run_on
    added = text.delete_prefix(BEFORE)
    assert_includes added, "module ::Rails\n  def self.application: () -> ::Rails::Application\n"
    assert_includes added, "  def routes: () -> ::Rails::_ApplicationRoutes\n  def config: () -> ::Rails::_ApplicationConfig\n  def credentials: "
    assert_includes added, "interface ::Rails::_ApplicationConfig\n  def stamp_host: () -> ::String\nend\n"
    assert_includes added, "class ::StampLink\n  def self.host: () -> ::String\n  def self.of: "
    assert_equal ["stamp_host"], report[:options].map { _1[:name] }
    assert_equal %w[host of], report[:forwarders].map { _1[:name] }
    assert_equal SEEN, report[:observations]
    assert_equal 3, report[:assumptions].size
  end

  def test_the_examples_hold_on_the_written_signatures
    require_relative "../../../../application/portable"
    text, report = run_on
    # The route helper with no argument, and the two forwarders as Integers.
    assert_equal 3, surface.probe(text, report)
  end

  def test_no_reader_adds_nothing
    application = "module Parcel\n  class Application < Rails::Application\n  end\nend\n"
    assert_equal [BEFORE, { unresolved: "no backed Rails application readers" }],
      run_on(application:, paths: [])
  end

  def test_a_reserved_option_is_not_typed
    _, report = run_on(seen: SEEN.merge("reserved_config" => %w[stamp_host]), paths: [])
    assert_nil report[:options]
  end

  def test_no_conformance_adds_nothing
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config/application.rb"), APPLICATION)
      File.write(File.join(root, "config/environment.rb"), BOOT)
      assert_equal [BEFORE, { unresolved: "no conformance ran" }],
        written("application_surface", text: BEFORE, files: FILES, root: File.realpath(root))
    end
  end

  def test_methods_on_the_application_object_itself
    files = { "config/application.rb" => <<~RUBY }
      module Parcel
        class Application < Rails::Application
        end
      end

      class << Rails.application
        def domain = "example.com"
        def open?(at) = true

        private

        def secret = nil
      end
    RUBY
    assert_equal %w[domain open?], surface.singleton_methods(files)
  end

  def test_requires_an_unmodified_application_registration
    assert boot("module Parcel; class Application < Rails::Application; end; end")
    refute boot("class Application < Rails::Application; def self.instance; end; end")
    refute boot("class Application < Rails::Engine; end")
  end

  def test_only_emits_unique_used_literal_config_options
    application = 'class Application < Rails::Application; config.receipt_host = "example.com"; end'
    files = { "app/service.rb" => "class Service; def host = Rails.application.config.receipt_host; end" }
    config = { "config/application.rb" => application }
    app = boot(application)
    assert_equal ["receipt_host"], surface.config_contract(app, files, config, []).map { _1.fetch(:name) }
    assert_empty surface.config_contract(app, files, config, ["receipt_host"])
    config["config/environments/test.rb"] = "config.receipt_host = nil"
    assert_empty surface.config_contract(app, files, config, [])
  end

  def test_projects_only_conformanceed_helpers_without_local_overrides
    ruby = <<~RUBY
      class ReceiptLink
        include(::Rails.application.routes.url_helpers)
        attr_reader :orders_path
        def initialize(order) = @order = order
      end
    RUBY
    files = { "app/services/receipt_link.rb" => ruby }
    helpers = [
      { "name" => "order_path", "included" => true },
      { "name" => "orders_path", "included" => true },
      { "name" => "receipt_path", "included" => false }
    ]
    assert_equal [["ReceiptLink", 2, ["order_path"]]],
      PortableIncludedRoutes.scan(files, helpers, "").map { _1.values_at(:owner, :line, :methods) }
    constructor = PortableIncludedRoutes.scan(files, helpers, "").first.fetch(:constructor)
    assert_equal({ line: 4, argument: "order", slot: "@order" }, constructor)

    files["app/services/receipt_link.rb"] = ruby.sub("@order = order", "@order = order.to_param")
    refute PortableIncludedRoutes.scan(files, helpers, "").first.key?(:constructor)

    files["app/services/receipt_link.rb"] = ruby.sub("attr_reader :orders_path", "prepend CompetingHelpers")
    assert_empty PortableIncludedRoutes.scan(files, helpers, "")
  end

  def test_forwards_only_unmodified_arguments_and_known_readers
    source = <<~RUBY
      class ReceiptLink
        def self.host = Rails.application.config.receipt_host
        def self.path_of(order) = Rails.application.routes.url_helpers.order_path(order)
        def self.changed(order) = Rails.application.routes.url_helpers.order_path(order.to_s)
      end
    RUBY
    rows = surface.wrappers({ "app/services/receipt_link.rb" => source },
      [{ name: "receipt_host", type: "::String" }], [{ "name" => "order_path", "required" => ["id"] }],
      "class ::ReceiptLink\nend\n")
    assert_equal [["host", "receipt_host"], ["path_of", "order_path"]], rows.map { _1.values_at(:name, :target) }
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_application"

class PortableApplicationTest < Minitest::Test
  BOOT = "require_relative \"application\"\nRails.application.initialize!\n"

  def boot(application)
    PortableApplication.boot("config/application.rb" => application, "config/environment.rb" => BOOT)
  end

  def test_declares_the_other_methods_untyped_and_skips_operators
    lines = PortableApplication.untyped(%w[root logger == [] application logger], %w[application], "self.").lines
    assert_equal ["  def self.logger: #{PortableApplication::UNTYPED}\n", "  def self.root: #{PortableApplication::UNTYPED}\n"], lines
  end

  def test_methods_on_the_application_object_itself
    files = { "config/application.rb" => <<~RUBY }
      module Shop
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
    assert_equal %w[domain open?], PortableApplication.singleton_methods(files)
  end

  def test_requires_an_unmodified_application_registration
    assert boot("module Shop; class Application < Rails::Application; end; end")
    refute boot("class Application < Rails::Application; def self.instance; end; end")
    refute boot("class Application < Rails::Engine; end")
  end

  def test_only_emits_unique_used_literal_config_options
    application = 'class Application < Rails::Application; config.receipt_host = "example.com"; end'
    files = { "app/service.rb" => "class Service; def host = Rails.application.config.receipt_host; end" }
    config = { "config/application.rb" => application }
    app = boot(application)
    assert_equal ["receipt_host"], PortableApplication.config_contract(app, files, config, []).map { _1.fetch(:name) }
    assert_empty PortableApplication.config_contract(app, files, config, ["receipt_host"])
    config["config/environments/test.rb"] = "config.receipt_host = nil"
    assert_empty PortableApplication.config_contract(app, files, config, [])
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
    rows = PortableApplication.wrappers({ "app/services/receipt_link.rb" => source },
      [{ name: "receipt_host", type: "::String" }], [{ "name" => "order_path", "required" => ["id"] }],
      "class ::ReceiptLink\nend\n")
    assert_equal [["host", "receipt_host"], ["path_of", "order_path"]], rows.map { _1.values_at(:name, :target) }
  end
end

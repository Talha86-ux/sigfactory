# frozen_string_literal: true

# An invented shop: just enough of a Rails app for sigfactory to reflect.
require_relative "boot"
require "rails"
require "active_model/railtie"
require "active_record/railtie"
require "action_mailer/railtie"
require "action_cable/engine"

Bundler.require(*Rails.groups)
require_relative "../vendor/tracking/tracking"

module Shop
  class Application < Rails::Application
    config.load_defaults 8.1
    config.eager_load = false
    config.logger = Logger.new(nil)
    config.active_record.logger = nil
    # An option of the app's own, which Rails answers by method_missing.
    config.receipt_host = "receipts.example.com"

    overrides = "#{root}/app/services/overrides"
    Rails.autoloaders.main.ignore(overrides)
    config.to_prepare do
      Dir.glob("#{overrides}/**/*_override.rb").sort.each { load _1 }
    end
  end
end

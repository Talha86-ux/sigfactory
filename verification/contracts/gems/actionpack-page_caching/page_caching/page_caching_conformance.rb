# frozen_string_literal: true

# Inspect the public methods on a fresh controller base in the archive
# process. Do not boot an application or send a request to the cache.

require_relative "../../../conformance"

Contracts::Conformance.run("page_caching", on: :archives, dependencies_of: %w[actionpack]) do |check|
  require "action_controller"
  require "action_controller/page_caching"

  base = ActionController::Base
  # A missing or private method must withhold the declaration too.
  parameters = {
    cache_page: base.public_methods.include?(:cache_page) ? base.public_method(:cache_page) : nil,
    directory: base.public_methods.include?(:page_cache_directory) ? base.public_method(:page_cache_directory) : nil,
    reader: base.public_method_defined?(:page_cache_directory) ? base.public_instance_method(:page_cache_directory) : nil
  }.transform_values { |method| method&.parameters&.map(&:first) }
  check.saw(parameters: parameters)
end

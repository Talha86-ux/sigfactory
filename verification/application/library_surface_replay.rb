# frozen_string_literal: true

# Lists the methods the locked Rails classes answer, so a contract that
# declares one of them, or an interface that stands for a relation, refuses
# none of the others. It loads the frameworks without the app: a method a gem
# or the app adds on boot is not listed, and stays refused.

require "json"

lock = File.read(ARGV.fetch(0))
FRAMEWORKS = %w[activesupport activemodel activerecord actionpack actionview activejob actionmailer railties].freeze
locked = FRAMEWORKS.to_h { [_1, lock[/^    #{_1} \(([^)]+)\)/, 1]] }
require "rails"
require "active_record"
require "action_controller"
require "action_controller/test_case"
require "action_dispatch/testing/integration"
require "active_support/test_case"
require "action_mailer"
require "action_mailer/test_case"
require "active_job"
require "active_job/test_helper"
loaded = FRAMEWORKS.to_h { [_1, Gem.loaded_specs[_1]&.version&.to_s] }
unless loaded == locked
  puts JSON.pretty_generate(unresolved: "Rails surface replay version mismatch", locked:, loaded:)
  exit
end

names = ->(list) { list.map(&:to_s).uniq.sort }
CLASSES = {
  "ActiveRecord::Base" => ActiveRecord::Base, "ActionController::Base" => ActionController::Base,
  "ActionController::TestCase" => ActionController::TestCase, "ActionDispatch::IntegrationTest" => ActionDispatch::IntegrationTest,
  "ActiveSupport::TestCase" => ActiveSupport::TestCase, "ActionMailer::Base" => ActionMailer::Base, "ActiveJob::Base" => ActiveJob::Base
}.freeze
classes = CLASSES.transform_values do |klass|
  { instance: names.(klass.public_instance_methods - Object.public_instance_methods),
    private_instance: names.(klass.private_instance_methods - Object.private_instance_methods),
    singleton: names.(klass.singleton_class.public_instance_methods - Class.public_instance_methods) }
end
# A relation and an association proxy answer their own methods; the model's
# class methods they forward are the app's, and are not listed here.
interfaces = {
  query: names.(ActiveRecord::Relation.public_instance_methods - Object.public_instance_methods),
  rows: names.(ActiveRecord::Associations::CollectionProxy.public_instance_methods - Object.public_instance_methods)
}
puts JSON.pretty_generate(versions: loaded, classes:, interfaces:)

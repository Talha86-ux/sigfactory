# frozen_string_literal: true

# Lists the methods the locked Rails classes answer, so a contract that
# declares one of them, or an interface that stands for a relation, refuses
# none of the others. It loads the frameworks without the app: a method a gem
# or the app adds on boot is not listed, and stays refused.
# It also lists the require name of each file that Ruby's start, Bundler,
# and the frameworks loaded, which says which standard libraries a process
# with these gems has before the app requires one itself. So this file
# requires nothing of its own before that list is taken.

lock = File.read(ARGV.fetch(0))
# The app root, whose sources name the other framework constants to list.
root = ARGV[1]
FRAMEWORKS = %w[activesupport activemodel activerecord actionpack actionview activejob actionmailer railties actioncable actionmailbox].freeze
locked = FRAMEWORKS.to_h { [_1, lock[/^    #{_1} \(([^)]+)\)/, 1]] }
require "rails"
require "active_record"
require "action_controller"
require "action_mailer"
require "active_job"
# Action Cable only where the app locks it, so the versions still match.
require "action_cable" if locked["actioncable"]
# Action Mailbox the same way. Its records load only when named, so the
# base needs no database.
if locked["actionmailbox"]
  require "action_mailbox"
  require "action_mailbox/base"
end
# A file two load paths hold counts under the longer one, the folder that
# is nearer to it. A name deeper than one folder is no library's own.
load_roots = $LOAD_PATH.map { File.join(File.expand_path(_1), "") }.sort_by { -_1.size }
features = $LOADED_FEATURES.filter_map do |feature|
  load_root = load_roots.find { feature.start_with?(_1) } or next
  feature.delete_prefix(load_root).sub(/\.(?:rb|so|bundle|dll)\z/, "")
end.grep(%r{\A[a-z0-9_]+(?:/[a-z0-9_]+)?\z}).uniq.sort
# The test cases load more of the standard library, such as what Minitest
# needs. A booted app has none of that, so they come after the list.
require "json"
require "action_controller/test_case"
require "action_dispatch/testing/integration"
require "active_support/test_case"
require "action_mailer/test_case"
require "active_job/test_helper"
require "action_view/test_case"
require "action_mailer/preview"
if locked["actioncable"]
  require "action_cable/connection/test_case"
  require "action_cable/channel/test_case"
end
require "action_mailbox/test_case" if locked["actionmailbox"]
loaded = FRAMEWORKS.to_h { [_1, Gem.loaded_specs[_1]&.version&.to_s] }
unless loaded == locked
  puts JSON.pretty_generate(unresolved: "Rails surface replay version mismatch", locked:, loaded:)
  exit
end

# A test helper that requires rails/test_help has Active Support's test
# case include Active Record's test modules, as that file's on_load block
# does. That file also starts autorun and the schema check, which need the
# app, so the replay includes the same modules itself.
test_help = root && Dir.glob("test/**/*.rb", base: root).any? do |path|
  File.read(File.join(root, path)).match?(/^\s*require\s+["']rails\/test_help["']/)
end
if test_help
  require "active_record/testing/query_assertions"
  ActiveSupport::TestCase.include(ActiveRecord::TestDatabases, ActiveRecord::TestFixtures, ActiveRecord::Assertions::QueryAssertions)
end
# A test file that requires a gem's Minitest integration, such as
# webmock/minitest, has that gem include its assertions into
# Minitest::Test, which the test cases inherit. Such a file only mixes in
# and needs no app, so the replay requires the same ones.
integrations = root ? Dir.glob("test/**/*.rb", base: root).flat_map do |path|
  File.read(File.join(root, path)).scan(/^\s*require\s+["']([a-z][\w-]*\/minitest)["']/).flatten
end.uniq.sort : []
integrations.each do |feature|
  require feature
rescue LoadError
  next
end
names = ->(list) { list.map(&:to_s).uniq.sort }
CLASSES = {
  "ActiveRecord::Base" => ActiveRecord::Base, "ActionController::Base" => ActionController::Base,
  "ActionController::TestCase" => ActionController::TestCase, "ActionDispatch::IntegrationTest" => ActionDispatch::IntegrationTest,
  "ActiveSupport::TestCase" => ActiveSupport::TestCase, "ActionMailer::Base" => ActionMailer::Base, "ActiveJob::Base" => ActiveJob::Base,
  "ActionController::Parameters" => ActionController::Parameters, "ActionDispatch::Request" => ActionDispatch::Request,
  "ActionController::MimeResponds::Collector" => ActionController::MimeResponds::Collector
}.freeze
surface = lambda do |value|
  klass = value.is_a?(Class)
  base = klass ? Object : Module.new
  # The nearest superclass Ruby itself defines, which RBS core declares.
  core = klass ? value.ancestors.grep(Class).drop(1).find { _1.name && !_1.name.include?("::") && Object.const_source_location(_1.name) == [] } : nil
  { kind: klass ? "class" : "module", superclass: klass ? value.superclass&.name : nil, core_superclass: core&.name,
    instance: names.(value.public_instance_methods - base.public_instance_methods),
    private_instance: names.(value.private_instance_methods - base.private_instance_methods),
    singleton: names.(value.singleton_class.public_instance_methods - (klass ? Class : Module).public_instance_methods),
    # A class whose own initialize is not Object's takes what new passes it.
    initializes: klass && ![Object, BasicObject].include?(value.instance_method(:initialize).owner) }
end
classes = CLASSES.transform_values(&surface)
# An integration test hands a message it does not answer to its session
# when the session answers it (Integration::Runner#method_missing), so it
# answers the session's public methods too, such as response.
if ActionDispatch::Integration::Runner.private_instance_methods(false).include?(:method_missing)
  session = ActionDispatch::Integration::Session
  forwarded = names.(session.public_instance_methods - Object.public_instance_methods)
  classes["ActionDispatch::IntegrationTest"][:instance] = (classes["ActionDispatch::IntegrationTest"][:instance] | forwarded).sort
end
# Each other framework class or module the app's sources name, such as a
# test case, a helper module or a mailer preview, that the frameworks
# loaded above define. It lists every method the value answers, its
# ancestors' included, so a declaration with no superclass refuses none.
FRAMEWORK = /\b(?:Arel|ActiveRecord|ActiveModel|ActiveSupport|ActiveJob|ActionController|ActionDispatch|ActionMailer|ActionView|ActionCable|ActionMailbox)(?:::[A-Z]\w*)+/
named = root ? Dir.glob("{app,lib,test,config}/**/*.rb", base: root).flat_map { File.read(File.join(root, _1)).scan(FRAMEWORK) } : []
# An app helper runs in a view, an ActionView::Base, so its methods answer.
named << "ActionView::Base" if root && Dir.glob("app/helpers/**/*.rb", base: root).any?
# The outer names too, so a nested module is declared inside modules, not
# names that may be classes.
named = named.flat_map { |name| parts = name.split("::"); (2..parts.size).map { parts.first(_1).join("::") } }
referenced = named.uniq.sort.each_with_object({}) do |name, found|
  next if classes.key?(name)
  value = begin
    Object.const_get(name)
  rescue NameError, LoadError
    next
  end
  next unless value.is_a?(Module) && value.name == name
  found[name] = surface.(value)
end
# A relation and an association proxy answer their own methods; the model's
# class methods they forward are the app's, and are not listed here.
interfaces = {
  query: names.(ActiveRecord::Relation.public_instance_methods - Object.public_instance_methods),
  rows: names.(ActiveRecord::Associations::CollectionProxy.public_instance_methods - Object.public_instance_methods)
}
puts JSON.pretty_generate(versions: loaded, classes:, referenced:, interfaces:, features:)

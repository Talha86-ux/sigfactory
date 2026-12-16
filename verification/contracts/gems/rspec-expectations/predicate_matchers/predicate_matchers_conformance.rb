# frozen_string_literal: true

# Calls RSpec's dynamic matchers on an object of its own in the shop: it
# notes the matcher class each form makes, that each matcher calls the
# predicate its name says, and what another name does. It writes nothing.

require_relative "../../../conformance"

Contracts::Conformance.run("predicate_matchers", plan: :required) do |check|
  require "rspec/expectations"
  host = Object.new.extend(RSpec::Matchers)
  value = Object.new
  def value.ready? = true
  def value.has_parts? = true
  check.holds("no def holds the names") { %i[be_ready be_a_ready be_an_ready have_parts].none? { RSpec::Matchers.method_defined?(_1) || RSpec::Matchers.private_method_defined?(_1) } }
  calls = { "be_x" => :be_ready, "be_a_x" => :be_a_ready, "be_an_x" => :be_an_ready, "have_x" => :have_parts, "other" => :sigfactory_other }
  matchers = check.observing do
    calls.transform_values do |name|
      host.__send__(name).class.name
    rescue NoMethodError
      "NoMethodError"
    end
  end
  predicates = check.observing { calls.except("other").transform_values { host.__send__(_1).matches?(value) } }
  responds = { "be_x" => host.respond_to?(:be_ready, true), "have_x" => host.respond_to?(:have_parts, true), "other" => host.respond_to?(:sigfactory_other, true) }
  check.saw(matchers:, predicates:, responds:)
end

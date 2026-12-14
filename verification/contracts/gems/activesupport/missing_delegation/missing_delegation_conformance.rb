# frozen_string_literal: true

# Runs delegate_missing_to on the bundle's own Active Support, through a
# strict and an optional forwarder, and hands the contract one fact: the
# methods that Active Record's base class, the application's base class,
# and nil answer, which a model never forwards. It boots the application
# for those classes.

require_relative "../../../conformance"

Contracts::Conformance.run("missing_delegation", database: :memory, plan: :required) do |check|
  target = Class.new do
    def name = "forwarded"
    def local = "target"
    def render(value, prefix:) = "#{prefix}#{value}"

    private

    def secret = "private"
  end
  strict = Class.new do
    def initialize(record)
      @record = record
    end

    attr_reader :record
    delegate_missing_to :record

    def local = "owner"
  end
  optional = Class.new(strict) { delegate_missing_to :record, allow_nil: true }

  delegation = File.join(Gem.loaded_specs.fetch("activesupport").full_gem_path, "lib/active_support/delegation.rb")
  check.observing do
    forwarder = strict.new(target.new)
    check.holds("the generated method_missing is the one of the locked file") do
      forwarder.method(:method_missing).source_location&.first == delegation
    end
    check.holds("a public reader of the target is forwarded") { forwarder.respond_to?(:name) && forwarder.name == "forwarded" }
    check.holds("keywords are forwarded") { forwarder.render("end", prefix: "start") == "startend" }
    check.holds("a method of the owner comes first") { forwarder.local == "owner" }
    check.holds("an absent target raises without allow_nil") do
      strict.new(nil).name
      false
    rescue ActiveSupport::DelegationError
      true
    end
    check.holds("an absent target gives nil with allow_nil: true") { optional.new(nil).name.nil? }
    check.holds("a private method of the target is not forwarded") do
      forwarder.secret
      false
    rescue NoMethodError => error
      error.name == :secret && !forwarder.respond_to?(:secret, true)
    end
    check.holds("marshal_dump and _dump are not forwarded") { !forwarder.respond_to?(:marshal_dump) && !forwarder.respond_to?(:_dump) }
  end

  reserved = [ActiveRecord::Base, ApplicationRecord, NilClass].flat_map do |klass|
    klass.instance_methods + klass.private_instance_methods + klass.protected_instance_methods
  end
  check.saw(reserved: reserved.map(&:to_s).uniq.sort)
end

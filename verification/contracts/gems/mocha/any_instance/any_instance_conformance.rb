# frozen_string_literal: true

# Extend two classes of our own in the archive process. Do not load a
# test framework or change the classes of the application.
require_relative "../../../conformance"

Contracts::Conformance.run("any_instance", on: :archives, dependencies_of: %w[mocha]) do |check|
  require "mocha/class_methods"
  parcel = Class.new.extend(Mocha::ClassMethods)
  label = Class.new.extend(Mocha::ClassMethods)
  check.observing do
    proxy = parcel.any_instance
    check.holds("the proxy belongs to the class") { proxy.stubba_object.equal?(parcel) }
    check.saw(proxy: proxy.class.name, repeated: proxy.equal?(parcel.any_instance), separate: !proxy.equal?(label.any_instance))
  end
end

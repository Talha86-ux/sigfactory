# frozen_string_literal: true

# A class keeps the object that stands for all its instances. Only the
# gem writes a signature, where the helper really supplied the module.
require_relative "../../../contract"

module Contracts
  class AnyInstance < Contract
    about "A class with the mocking methods returns the same instance proxy on each successful call."
    stands_on "mocha", "lib/mocha/class_methods.rb" => [
      "Mocha::ClassMethods#any_instance: @any_instance ||= AnyInstance.new(self)"
    ]
    at_run_time "@any_instance", assumed: "only the class method writes the proxy and the checked files leave the variable alone"
    assumes "the library still builds its own instance proxy and no other gem overwrites the variable"
    observed_by "any_instance_conformance", on: :archives

    TYPE = "() -> ::Mocha::ClassMethods::AnyInstance"
    gives "Mocha::ClassMethods#any_instance", TYPE, by: ["Mocha::ClassMethods#any_instance"], keeps: "@any_instance"

    def self.write(page)
      page.observed(proxy: "Mocha::ClassMethods::AnyInstance", repeated: true, separate: true)
    end

    # Lean decides what the conformance saw against the model of the kept
    # proxy.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      lean.decide "agrees", lean.string(seen.fetch("proxy")), seen.fetch("repeated").to_s, seen.fetch("separate").to_s,
        about: "any_instance gave the library's proxy, the same one on a second call, and another one on another class."
    end

    def self.examples(probe, _report)
      probe.with(ruby: "class Parcel\nend\n", rbs: "module Mocha\n  module ClassMethods\n    class AnyInstance\n    end\n  end\nend\nclass Parcel\n  def self.any_instance: #{TYPE}\nend\n")
      probe.accepts "Parcel.any_instance", as: "::Mocha::ClassMethods::AnyInstance"
      probe.refuses "Parcel.any_instance", as: "nil"
    end
  end
end

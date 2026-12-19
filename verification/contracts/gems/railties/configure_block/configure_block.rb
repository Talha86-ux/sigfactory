# frozen_string_literal: true

# Only the gem can name the booted application. The pipeline checks the
# block on an invented receiver without reading any application settings.
require_relative "../../../contract"

module Contracts
  class ConfigureBlock < Contract
    about "The application runs its configure block on itself and passes itself as the argument."
    stands_on "railties", "lib/rails/railtie.rb" => [
      "Rails::Railtie#configure: instance_eval(&block)"
    ]
    at_run_time "the receiver of configure", free: "instance_eval keeps the receiver as self and passes it to the block"
    assumes "The application keeps the same configure and instance_eval methods from configuration through boot."
    observed_by "configure_block_conformance", on: :archives

    TYPE = "() ?{ (self) [self: self] -> untyped } -> untyped"
    gives "%{application}#configure", TYPE, by: ["Rails::Railtie#configure"], expands: "configured_application", answered_by: "Rails::Railtie"

    # Lean decides what the conformance saw against the model of
    # instance_eval.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      lean.decide "agrees", *%w[receiver argument once].map { (seen.fetch(_1) == true).to_s },
        about: "The configure block ran once with self and the argument the receiver."
    end

    def self.write(page)
      page.observed(receiver: true, argument: true, once: true)
    end
  end
end

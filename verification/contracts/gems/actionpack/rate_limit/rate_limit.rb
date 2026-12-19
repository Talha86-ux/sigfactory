# frozen_string_literal: true

# The contract of `rate_limit` on a controller: it builds a cache key from
# the scope, an optional name, and the identity `by` gives, increments that
# key, and runs `with` (TooManyRequests by default) when the count exceeds
# `to`. The `by:` and `with:` lambdas run with the controller as self.
# The pipeline already writes each controller's overloads; this contract
# checks the behaviour and names TooManyRequests. README.md beside this
# file says what it stands on.
#
# Boundary: this file reads the controllers the parameter contract declared
# and what the conformance saw, and writes signatures. It loads no gem of
# the application; rate_limit_conformance.rb does.

require_relative "../../../contract"
require "readers/controllers"

module Contracts
  class RateLimit < Contract
    about "rate_limit on a controller: a cache key from the scope, name, and by identity, an increment, and TooManyRequests when the count exceeds to; by: and with: run on the controller."
    after "action_callbacks"

    stands_on "actionpack",
      "lib/action_controller/metal/rate_limiting.rb" => [
        "ActionController::RateLimiting::ClassMethods#rate_limit: def rate_limit(to:, within:, by: -> { request.remote_ip }, with: -> { raise TooManyRequests }, store: cache_store, name: nil, scope: nil, **options)",
        "ActionController::RateLimiting::ClassMethods#rate_limit: before_action -> { rate_limiting(to: to, within: within, by: by, with: with, store: store, name: name, scope: scope || controller_path) }, **options",
        "ActionController::RateLimiting#rate_limiting: by = by.is_a?(Symbol) ? send(by) : instance_exec(&by)",
        'ActionController::RateLimiting#rate_limiting: cache_key = ["rate-limit", scope, name, by].compact.join(":")',
        "ActionController::RateLimiting#rate_limiting: count = store.increment(cache_key, 1, expires_in: within)",
        "ActionController::RateLimiting#rate_limiting: if count && count > to",
        "ActionController::RateLimiting#rate_limiting: with.is_a?(Symbol) ? send(with) : instance_exec(&with)"
      ]
    stands_on "activesupport",
      "lib/active_support/cache/memory_store.rb" => [
        "ActiveSupport::Cache::MemoryStore#increment: modify_value(name, amount, **options)"
      ],
      # MemoryStore prepends LocalCache, whose increment answers first and
      # hands on what MemoryStore#increment returns.
      "lib/active_support/cache/strategy/local_cache.rb" => [
        "ActiveSupport::Cache::Strategy::LocalCache#increment: return super unless local_cache"
      ]
    at_run_time "the controller's cache_store",
      free: "the store can be any ActiveSupport::Cache::Store; the contract types it as untyped"
    at_run_time "the identity by returns",
      free: "by may return any value; the cache key stringifies it as Array#join does"
    observed_by "rate_limit_conformance", on: :archives
    assumes "ordinary controller request and cache dispatch", "no application replacement of rate_limit or rate_limiting"

    # One overload: by and with are each a lambda on the controller or a Symbol.
    def self.shape(owner, by_kind, with_kind)
      callback = "^() [self: ::#{owner}] -> untyped"
      by = by_kind == :callback ? callback : "Symbol"
      with = with_kind == :callback ? callback : "Symbol"
      "(to: untyped, within: untyped, ?by: #{by}, ?with: #{with}, ?store: untyped, ?name: untyped, ?scope: untyped, **untyped options) -> untyped"
    end

    def self.overloads(owner)
      %i[callback symbol].product(%i[callback symbol]).map { |by, with| shape(owner, by, with) }
    end

    def self.write(page)
      page.stop("no verified controller ancestry") unless page.wrote("strong_parameters")
      seen = page.observed(**SEEN)
      raise "Cache key construction changed" unless seen.fetch("keys") == KEYS
      raise "Limit outcomes changed" unless seen.fetch("limits") == LIMITS
      raise "Default with no longer raises TooManyRequests" unless seen.fetch("too_many")
      raise "by: or with: no longer runs on the controller" unless seen.fetch("by_self") && seen.fetch("with_self")
      raise "Symbol by: or with: dispatch changed" unless seen.fetch("by_symbol") && seen.fetch("with_symbol")

      # The pipeline already writes each controller's rate_limit overloads
      # (chain.rb, CONTROLLER_MACROS). This contract names the error the
      # default with: raises, and holds the controllers it checked.
      owners = Controllers.of(page.files).map { _1.fetch(:owner) }.select { |owner|
        page.written.methods(owner, :rate_limit, kind: :singleton).any?
      }
      unless page.text.match?(/class ::ActionController::ActionControllerError\b/)
        page.add("class ::ActionController::ActionControllerError < ::StandardError\nend\n")
      end
      page.add("class ::ActionController::TooManyRequests < ::ActionController::ActionControllerError\nend\n")
      page.note(owners:)
    end

    # What the conformance must see before the signatures say it.
    KEYS = [
      { "scope" => "sessions", "named" => false, "name" => "", "by" => "127.0.0.1", "key" => "rate-limit:sessions:127.0.0.1" },
      { "scope" => "sessions", "named" => true, "name" => "short-term", "by" => "127.0.0.1",
        "key" => "rate-limit:sessions:short-term:127.0.0.1" }
    ].freeze
    LIMITS = [
      { "to" => 2, "held" => true, "count" => 1, "limited" => false },
      { "to" => 2, "held" => true, "count" => 2, "limited" => false },
      { "to" => 2, "held" => true, "count" => 3, "limited" => true },
      { "to" => 2, "held" => false, "count" => 0, "limited" => false }
    ].freeze
    SEEN = { keys: KEYS, limits: LIMITS, too_many: true, by_self: true, with_self: true,
             by_symbol: true, with_symbol: true }.freeze

    def self.examples(probe, report)
      report.fetch("owners").each do |owner|
        probe.accepts "#{owner}.rate_limit(to: 1, within: 60, by: -> { nil }, with: -> { nil })", as: "untyped"
        probe.accepts "#{owner}.rate_limit(to: 1, within: 60, by: :create, with: :create)", as: "untyped"
        probe.accepts "#{owner}.rate_limit(to: 1, within: 60, by: -> { nil }, with: :create)", as: "untyped"
        probe.accepts "#{owner}.rate_limit(to: 1, within: 60, by: :create, with: -> { nil })", as: "untyped"
        probe.refuses "#{owner}.rate_limit(to: 1, within: 60, by: -> { missing_parcel })", as: "untyped",
          because: "Ruby::NoMethod"
        probe.refuses "#{owner}.rate_limit(to: 1, within: 60, with: -> { missing_parcel })", as: "untyped",
          because: "Ruby::NoMethod"
      end
    end

    def self.certify(lean, report, signatures)
      report.fetch("observations").fetch("keys").each do |row|
        lean.decide "checkKey", lean.record(
          scope: lean.word(row.fetch("scope")),
          named: row.fetch("named"),
          name: lean.string(row.fetch("name")),
          identity: lean.word(row.fetch("by")),
          key: lean.word(row.fetch("key"))
        ), about: "One cache key the conformance measured."
      end
      report.fetch("observations").fetch("limits").each do |row|
        lean.decide "checkLimit", lean.record(
          to: Integer(row.fetch("to")),
          held: row.fetch("held"),
          count: Integer(row.fetch("count")),
          limited: row.fetch("limited")
        ), about: "One rate_limiting outcome the conformance measured."
      end
      lean.decide "checkTooMany", true, report.fetch("observations").fetch("too_many"),
        about: "The default with: raises TooManyRequests when the limit is hit."
      lean.decide "onController", report.fetch("observations").fetch("by_self"),
        report.fetch("observations").fetch("with_self"),
        about: "by: and with: run on the controller."
      report.fetch("owners").each do |owner|
        written = signatures.overloads(owner, :rate_limit, kind: :singleton)
        lean.decide "onController", true, written == overloads(owner),
          about: "The written rate_limit of #{owner} keeps by: and with: on the controller."
      end
    end
  end
end

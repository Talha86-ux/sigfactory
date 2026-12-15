# frozen_string_literal: true

# The contract of a controller's flash and session inside a request: the
# flash is the request's FlashHash, the session answers a hash's reads and
# writes by a String or Symbol key, and a value read from either is
# untyped. README.md beside this file says what it stands on.
#
# Boundary: this file reads the report of the parameter contract and what
# the conformance saw, and writes signatures. It loads no gem of the
# application; flash_and_session_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class FlashAndSession < Contract
    about "A controller's flash and session inside a request: flash is the request's FlashHash and flash.now its FlashNow, " \
      "the session answers reads, writes, delete, keys, and fetch by a String or Symbol key, and a value read from either is untyped."
    after "cookies"

    stands_on "actionpack",
      "lib/action_dispatch/middleware/flash.rb" => [
        "def flash", "self.flash = Flash::FlashHash.from_session_value(session[\"flash\"])",
        "def self.from_session_value(value) # :nodoc:", "when FlashHash # Rails 3.1, 3.2", "new(flashes, flashes.keys)",
        "ActionDispatch::Flash::FlashNow#[]=: k = k.to_s", "ActionDispatch::Flash::FlashNow#[]: @flash[k.to_s]",
        "ActionDispatch::Flash::FlashHash#[]=: @flashes[k] = v", "ActionDispatch::Flash::FlashHash#[]: @flashes[k.to_s]",
        "@flashes.keys", "@flashes.key? name.to_s", "@flashes.delete key", "@flashes.empty?", "@now ||= FlashNow.new(self)",
        "ActionDispatch::Flash::FlashHash#keep: k ? self[k] : self", "ActionDispatch::Flash::FlashHash#discard: k ? self[k] : self"
      ],
      "lib/action_dispatch/request/session.rb" => [
        "@delegate[key.to_s] = value", "@delegate.delete key.to_s", "@delegate.key?(key.to_s)",
        "@delegate.replace(session.stringify_keys)", "@delegate.fetch(key.to_s, &block)"
      ],
      "lib/action_controller/test_case.rb" => ["@data = stringify_keys(session)", "@data.fetch(key.to_s, *args, &block)"]
    stands_on "rack-session",
      "lib/rack/session/abstract/id.rb" => ["Rack::Session::Abstract::SessionHash#[]: @data[key.to_s]",
        "@data.delete(key.to_s)", "@data.has_key?(key.to_s)"]
    at_run_time "the controller's request", assumed: "the controller runs inside a request that dispatch set, so flash and session " \
      "reach a request; in a class body, in initialize, or on a controller made with new they raise"
    at_run_time "the session object", assumed: "the session is an ActionDispatch::Request::Session, which a session store or the " \
      "disabled default gives, or the ActionController::TestSession of a controller test"
    at_run_time "the values the code stored", free: "a value read from the flash or the session is untyped, so the types say " \
      "nothing of what the code or the store's serializer put there"
    # It calls each method on both session classes and on a request's flash.
    observed_by "flash_and_session_conformance"
    assumes "standard Rails request dispatch: the controller runs inside a request",
      "no middleware or application code replaces the session object with one of another class"

    # The methods both session classes define, each with a key converted
    # with to_s. keys gives Strings: a load stringifies the stored hash and
    # each write converts its key.
    SESSION = <<~RBS
      module ::ActionDispatch
        class Request
          type session_key = ::String | ::Symbol
          interface _Session
            def []: (session_key) -> untyped
            def []=: (session_key, untyped) -> untyped
            def delete: (session_key) -> untyped
            def keys: () -> ::Array[::String]
            def key?: (session_key) -> bool
            def has_key?: (session_key) -> bool
            def include?: (session_key) -> bool
            def fetch: (session_key) ?{ (::String) -> untyped } -> untyped
                     | (session_key, untyped) -> untyped
            def to_hash: () -> ::Hash[::String, untyped]
            def to_h: () -> ::Hash[::String, untyped]
            def dig: (session_key, *untyped) -> untyped
          end
        end
      end
    RBS

    # keep and discard give the flash with no key and the value of one.
    FLASH = <<~RBS
      module ::ActionDispatch
        class Flash
          type key = ::String | ::Symbol
          class FlashNow
            def []: (key) -> untyped
            def []=: (key, untyped) -> untyped
            def alert=: (untyped) -> untyped
            def notice=: (untyped) -> untyped
          end
          class FlashHash
            def []: (key) -> untyped
            def []=: (key, untyped) -> untyped
            def now: () -> ::ActionDispatch::Flash::FlashNow
            def empty?: () -> bool
            def key?: (key) -> bool
            def keys: () -> ::Array[::String]
            def delete: (key) -> self
            def keep: () -> self
                    | (key) -> untyped
            def discard: () -> self
                       | (key) -> untyped
            def alert: () -> untyped
            def alert=: (untyped) -> untyped
            def notice: () -> untyped
            def notice=: (untyped) -> untyped
          end
        end
      end
    RBS

    # Base includes ActionController::Flash and API does not; both are
    # Metal, which hands session to the request.
    def self.write(page)
      page.stop("no verified controller ancestry") unless page.wrote("strong_parameters")
      page.observed(**SEEN)
      page.add(SESSION)
      page.add(FLASH)
      page.add("class ::ActionController::Base\n  def flash: () -> ::ActionDispatch::Flash::FlashHash\n" \
        "  def session: () -> ::ActionDispatch::Request::_Session\nend\n")
      return unless page.text.match?(/^class ::ActionController::API\b/)
      page.add("class ::ActionController::API\n  def session: () -> ::ActionDispatch::Request::_Session\nend\n")
    end

    # What the conformance must see. For each session class: the class,
    # what a read gives after a write by Symbol and by String, the keys,
    # key? before and after delete, what delete gave, and fetch with a
    # default and a block, and whether it has to_h (Request::Session aliases
    # to_hash, and TestSession gets it from Enumerable through each). For the flash: the classes of the flash and of
    # now, a read after a write, keys, and what delete, keep, and discard give.
    SESSIONS = [
      ["ActionDispatch::Request::Session", [1, 1], ["count"], [true, false], 1, ["none", "absent"], true],
      ["ActionController::TestSession", [1, 1], ["count"], [true, false], 1, ["none", "absent"], true]
    ].freeze
    FLASHES = ["ActionDispatch::Flash::FlashHash", "ActionDispatch::Flash::FlashNow", ["Saved", "Now"], %w[notice alert],
      [true, false], ["flash", "Saved", "flash"]].freeze
    SEEN = { "sessions" => SESSIONS, "flash" => FLASHES }.freeze

    def self.examples(probe, _report)
      probe.inherits "::ActionController::Base"
      probe.accepts 'flash[:notice] = "Saved"', as: "untyped"
      probe.accepts 'flash.now[:alert] = "Wrong"', as: "untyped"
      probe.accepts "flash.empty?", as: "bool"
      probe.accepts 'flash["notice"]', as: "untyped"
      probe.accepts "session[:user_id] = 1", as: "untyped"
      probe.accepts "session.delete(:user_id)", as: "untyped"
      probe.accepts "session.keys", as: "::Array[::String]"
      probe.accepts "session.fetch(:user_id, nil)", as: "untyped"
      probe.refuses "flash[1]", as: "untyped", because: "Ruby::ArgumentTypeMismatch"
      probe.refuses "session[1]", as: "untyped", because: "Ruby::ArgumentTypeMismatch"
      probe.refuses "session.keys", as: "::Array[::Symbol]"
      probe.refuses "flash.empty?", as: "::String"
    end
  end
end

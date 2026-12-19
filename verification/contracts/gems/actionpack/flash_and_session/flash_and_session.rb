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
      "the session is the request's Session or a controller test's TestSession, each answering reads, writes, delete, keys, " \
      "and fetch by a String or Symbol key, and a value read from either is untyped."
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
      "lib/action_dispatch/http/request.rb" => ["ActionDispatch::Request#default_session: Session.disabled(self)"],
      "lib/action_dispatch/request/session.rb" => [
        "new(nil, req, enabled: false).tap do",
        "@delegate[key.to_s] = value", "@delegate.delete key.to_s", "@delegate.key?(key.to_s)",
        "@delegate.replace(session.stringify_keys)", "@delegate.fetch(key.to_s, &block)"
      ],
      "lib/action_controller/test_case.rb" => ["@data = stringify_keys(session)", "@data.fetch(key.to_s, *args, &block)"],
      "lib/action_dispatch/testing/test_process.rb" => ["ActionDispatch::TestProcess#session: @request.session",
        "ActionDispatch::TestProcess#flash: @request.flash"]
    # The two lines that define the readers. Each is held by its digest in
    # the gem's file, not by a marker: a marker in a class body holds no
    # body.
    stands_on "actionpack", "lib/action_controller/metal.rb" => [], "lib/action_controller/metal/flash.rb" => []
    stands_on "actionview", "lib/action_view/helpers/controller_helper.rb" => []
    stands_on "rack", "lib/rack/request.rb" => ["Rack::Request::Helpers#session: set_header RACK_SESSION, default_session"]
    # The method that a `delegate` line becomes is written by these two.
    stands_on "activesupport",
      "lib/active_support/core_ext/module/delegation.rb" => ["def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"],
      "lib/active_support/delegation.rb" => ["ActiveSupport::Delegation::<<self#generate: owner.module_eval(method_def.join(\";\"), file, line)"]
    stands_on "rack-session",
      "lib/rack/session/abstract/id.rb" => ["Rack::Session::Abstract::SessionHash#[]: @data[key.to_s]",
        "@data.delete(key.to_s)", "@data.has_key?(key.to_s)"]
    at_run_time "the controller's request", assumed: "the controller runs inside a request that dispatch set, so flash and session " \
      "reach a request; in a class body, in initialize, or on a controller made with new they raise"
    at_run_time "the session object", assumed: "the session is an ActionDispatch::Request::Session, which a session store or the " \
      "disabled default gives, or the ActionController::TestSession of a controller test, which is a Rack::Session::Abstract::SessionHash"
    at_run_time "the request of a test", assumed: "a test that includes ActionDispatch::TestProcess holds the request it " \
      "drives in @request, an ActionDispatch::Request, as ActionController::TestCase and ActionView::TestCase set it"
    at_run_time "the controller of a view", assumed: "a view or a helper that reads flash or session renders for an Action " \
      "Controller controller, whose flash and session they are"
    at_run_time "the values the code stored", free: "a value read from the flash or the session is untyped, so the types say " \
      "nothing of what the code or the store's serializer put there"
    # It calls each method on both session classes and on a request's flash.
    observed_by "flash_and_session_conformance"
    assumes "standard Rails request dispatch: the controller runs inside a request",
      "no middleware or application code replaces the session object with one of another class"

    # The types the gem ships, which the pipeline writes and probes. The
    # session is a request's Session, which a store or the disabled default
    # gives, or the TestSession of a controller test. TestSession is named
    # by its superclass, Rack's SessionHash: the file that defines it loads
    # only with a controller test, so an app's boot may not hold the name,
    # and Rack's session file loads with Action Dispatch's.
    FLASH_TYPE = "() -> ::ActionDispatch::Flash::FlashHash"
    SESSION_TYPE = "() -> (::ActionDispatch::Request::Session | ::Rack::Session::Abstract::SessionHash)"
    # The parameters of a delegate line's def, as the skeleton writes them:
    # generate writes (...) when it cannot read the target's method.
    SHAPE = "(*untyped, **untyped)"
    # What each type stands on: the two methods that make a delegate line
    # a def, and the reader it calls.
    DELEGATE = ["Module#delegate", "ActiveSupport::Delegation::<<self#generate"].freeze
    # A controller's flash and session read its request, and a view's read
    # its controller's, so they stand on what writes the request too.
    REQUEST = "ActionController::Metal#request"
    gives "ActionController::Base#flash", FLASH_TYPE, defined_by: "delegate :flash, to: :request", shape: SHAPE,
      by: [*DELEGATE, "ActionDispatch::Flash::RequestMethods#flash"], through: REQUEST
    gives "ActionController::Metal#session", SESSION_TYPE, defined_by: %(delegate :session, to: "@_request"), shape: SHAPE,
      by: [*DELEGATE, "Rack::Request::Helpers#session", "ActionDispatch::Request#default_session"], through: REQUEST
    # A test that includes TestProcess reads the flash and the session of
    # its request. In a controller of such a test, as ActionView::TestCase's
    # TestController, TestProcess answers the names ahead of the
    # controller's own, so the gem types a controller's only when these
    # have the same types.
    # A view reads its controller's. ActionView::TestCase includes the
    # helper ahead of TestProcess, so it has the same types too.
    HELPER = "delegate(*CONTROLLER_DELEGATES, to: :controller)"
    gives "ActionView::Helpers::ControllerHelper#flash", FLASH_TYPE, defined_by: HELPER, shape: SHAPE,
      by: [*DELEGATE, "ActionDispatch::Flash::RequestMethods#flash"], through: REQUEST
    gives "ActionView::Helpers::ControllerHelper#session", SESSION_TYPE, defined_by: HELPER, shape: SHAPE,
      by: [*DELEGATE, "Rack::Request::Helpers#session", "ActionDispatch::Request#default_session"], through: REQUEST
    gives "ActionDispatch::TestProcess#flash", FLASH_TYPE, by: ["ActionDispatch::TestProcess#flash", "ActionDispatch::Flash::RequestMethods#flash"]
    gives "ActionDispatch::TestProcess#session", SESSION_TYPE,
      by: ["ActionDispatch::TestProcess#session", "Rack::Request::Helpers#session", "ActionDispatch::Request#default_session"]

    # The methods both session classes answer, each with a key converted
    # with to_s. keys gives Strings: a load stringifies the stored hash and
    # each write converts its key.
    SESSION_METHODS = <<~RBS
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
    RBS
    SESSION = "module ::ActionDispatch\n  class Request\n    type session_key = ::String | ::Symbol\n    class Session\n" \
      "#{SESSION_METHODS.gsub(/^/, ' ' * 6)}    end\n  end\nend\n" \
      "module ::Rack\n  module Session\n    module Abstract\n      class SessionHash\n" \
      "        type session_key = ::ActionDispatch::Request::session_key\n" \
      "#{SESSION_METHODS.gsub(/^/, ' ' * 8)}      end\n    end\n  end\nend\n"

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
      page.add("class ::ActionController::Base\n  def flash: #{FLASH_TYPE}\n  def session: #{SESSION_TYPE}\nend\n")
      page.add("module ::ActionView::Helpers::ControllerHelper\n  def flash: #{FLASH_TYPE}\n  def session: #{SESSION_TYPE}\nend\n") if page.text.match?(/^module ::ActionView::Helpers::ControllerHelper\b/)
      page.add("module ::ActionDispatch::TestProcess\n  def flash: #{FLASH_TYPE}\n  def session: #{SESSION_TYPE}\nend\n") if page.text.match?(/^module ::ActionDispatch::TestProcess\b/)
      return unless page.text.match?(/^class ::ActionController::API\b/)
      page.add("class ::ActionController::API\n  def session: #{SESSION_TYPE}\nend\n")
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

    # Lean holds what the conformance saw to the model, which replays the
    # same calls: each session class and the flash answered as the model
    # does. keys gives Array[String] because the model proves every key a
    # String, so the writer stops where the written keys say otherwise.
    # The conformance writes the flash itself as "flash" where delete and
    # discard give it.
    KEYED = ["ActionDispatch::Request::Session", "Rack::Session::Abstract::SessionHash", "ActionDispatch::Flash::FlashHash"].freeze

    def self.certify(lean, report, signatures)
      KEYED.each { raise "Changed keys of #{_1}" unless signatures.overloads(_1, :keys).include?("() -> ::Array[::String]") }
      seen = report.fetch("observations")
      value = lambda do |given, self_mark: false|
        case given
        when Integer then "(.int (#{given}))"
        when "flash" then self_mark ? ".self" : ".text #{lean.word(given)}"
        when String then ".text #{lean.string(given)}"
        when nil then ".nil_"
        else ".other"
        end
      end
      pair = ->(two) { lean.tuple(*two.map { value.(_1) }) }
      bools = ->(two) { lean.tuple(*two.map { _1 == true ? "true" : "false" }) }
      sessions = seen.fetch("sessions").map do |_, reads, keys, held, deleted, fetched, to_h|
        lean.record(reads: pair.(reads), keys: lean.list(keys.map { lean.string(_1) }), held: bools.(held),
          deleted: value.(deleted), fetched: pair.(fetched), toH: to_h == true ? "true" : "false")
      end
      _, _, reads, keys, held, results = seen.fetch("flash")
      flash = lean.record(reads: pair.(reads), keys: lean.list(keys.map { lean.string(_1) }), held: bools.(held),
        results: lean.list(results.map { value.(_1, self_mark: true) }))
      lean.decide "agrees", "(#{lean.list(sessions)} : List SessionSeen)", "(#{flash} : FlashSeen)",
        about: "Each session class and the flash answered the conformance's calls as the model does."
    end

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

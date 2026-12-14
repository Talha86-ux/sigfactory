# frozen_string_literal: true

# What the contract writes for made-up models, as the stage it was moved
# from wrote it: `bool` for a method ending in `true` after `false` exits,
# with or without the part `cable`, and the subscribers or nil for a
# broadcast only where that part stands and the test adapter is named.
# No target writes a broadcast method today, so these bytes are held here.

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "../../contract_case"
require_relative "effects"

class EffectsTest < Minitest::Test
  include Contracts::ContractCase

  TEST_ADAPTER = "test:\n  adapter: test\n"
  REPORT = { models: [{ owner: "Parcel" }], contracts: { assertions: { classes: [] } } }.freeze

  def infer(body, cable = true, config: TEST_ADAPTER, report: REPORT, files: {})
    files = files.merge("app/models/parcel.rb" => "class Parcel < ApplicationRecord\n#{body}\nend")
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p("#{root}/config")
      File.write("#{root}/config/cable.yml", config) if config
      written("effects", files:, report:, root:, sources: {}, parts: cable ? [:cable] : [])
    end
  end

  SHIP = <<~SOURCE
    def ship
      return if hidden?
      notify
    end
    def ready?
      return false if hidden?
      true
    end
    private
    def notify
      broadcast_replace_to self
    end
  SOURCE

  # The bytes the stage wrote before the move, for the part standing and not.
  def test_a_broadcast_method_and_a_true_method
    text, report = infer(SHIP)
    assert_equal "class ::Parcel\n  def ready?: () -> bool\n  def ship: () -> ::Array[top]?\nend\n", text
    assert_equal [["ready?", "bool", "literal", true], ["notify", "::Array[top]?", "broadcast_replace_to", false],
      ["ship", "::Array[top]?", "notify", true]], report[:rows].map { _1.values_at(:name, :result, :via, :emitted) }
    assert report[:cable]
    text, report = infer(SHIP, false)
    assert_equal "class ::Parcel\n  def ready?: () -> bool\nend\n", text
    refute report[:cable]
  end

  # An argument's type is the one class every call of the tests gives.
  def test_an_argument_from_the_calls_of_the_tests
    files = { "test/models/parcel_test.rb" => "class ParcelTest < ActiveSupport::TestCase\n  test \"ships\" do\n    @parcel.ship_to(\"dock\")\n  end\nend\n" }
    report = REPORT.merge(contracts: { assertions: { classes: [{ name: "ParcelTest", path: "test/models/parcel_test.rb", line: 1 }] },
      flow: { fixtures: {}, bindings: { "ParcelTest" => { :@parcel => { owner: "Parcel", optional: false } } } } })
    text, = infer("def ship_to(place)\n  broadcast_append_to self\nend", report:, files:)
    assert_equal "class ::Parcel\n  def ship_to: (::String) -> ::Array[top]?\nend\n", text
  end

  def test_the_test_adapter_must_be_named_without_erb
    ["test:\n  adapter: async\n", "test:\n  adapter: <%= ENV['A'] %>\n", "- test\n", "test: [\n", nil].each do |config|
      text, report = infer(SHIP, config:)
      assert_equal "class ::Parcel\n  def ready?: () -> bool\nend\n", text, config.inspect
      refute report[:cable]
    end
  end

  def test_transport_is_conditional
    code = SHIP.sub(/def ready\?.*?end\n/m, "")
    assert_empty infer(code, false).first
    sig, facts = infer(code)
    assert_includes sig, "def ship: () -> ::Array[top]?"
    refute_includes sig, "def notify"
    assert_equal 2, facts[:rows].size
    assert_empty infer(code.sub("return if", "return 1 if")).first
    assert_empty infer(code.sub("notify\n", "notify(1)\n")).first
    assert_empty infer(code + "def broadcast_replace_to(x) = 1").first
  end

  def test_cycles_and_unsupported_control_flow
    assert_empty infer("def a = b\ndef b = a").first
    assert_empty infer("def a; broadcast_append_to self; rescue; 3; end").first
    assert_empty infer("def a; return false if b; broadcast_replace_to self; end").first
    assert_empty infer("def a(x = 1); broadcast_replace_to self; end").first
    assert_includes infer("def a; return false if b; true; end", false).first, "def a: () -> bool"
  end

  def reads(body)
    klass = PortableSchema.parse("class StampTest; test 'works' do; member = parcels(:one); #{body}; end; end").first
    Contracts::Effects.local_reads(klass, { "parcels" => { owner: "Parcel", labels: ["one"] } }).values
  end

  def test_local_fixture
    assert_equal ["::Parcel"], reads("check { notify(member) }")
    assert_empty reads("check { |member| notify(member) }")
    assert_empty reads("member = nil; notify(member)")
  end
end

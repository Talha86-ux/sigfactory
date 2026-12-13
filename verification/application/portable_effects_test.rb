# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_effects"

class PortableEffectsTest < Minitest::Test
  def infer(body, source = true)
    files = { "app/models/item.rb" => "class Item < ApplicationRecord\n#{body}\nend" }
    report = { models: [{ owner: "Item" }], assertions: { classes: [] } }
    PortableEffects.render(files, report, "", source)
  end

  def test_transport_is_conditional
    code = <<~SOURCE
      def refresh
        return if hidden?
        notify
      end
      private
      def notify
        broadcast_replace_to self
      end
    SOURCE
    assert_empty infer(code, nil).first
    sig, facts = infer(code)
    assert_includes sig, "def refresh: () -> ::Array[top]?"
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
    assert_includes infer("def a; return false if b; true; end", nil).first, "def a: () -> bool"
  end

  def reads(body)
    klass = PortableSchema.parse("class StoreTest; test 'works' do; member = users(:one); #{body}; end; end").first
    PortableEffects.local_reads(klass, { "users" => { owner: "User", labels: ["one"] } }).values
  end

  def test_local_fixture
    assert_equal ["::User"], reads("check { notify(member) }")
    assert_empty reads("check { |member| notify(member) }")
    assert_empty reads("member = nil; notify(member)")
  end
end

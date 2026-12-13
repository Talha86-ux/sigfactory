# frozen_string_literal: true

require "minitest/autorun"
require_relative "../application/portable"
require_relative "portable_core_ext"

class PortableCoreExtTest < Minitest::Test
  def test_declares_bool_blank_and_safe_buffer
    signature = <<~RBS
      module ::ActiveSupport
      end
      class ::ActiveSupport::TimeWithZone
      end
      module ::User
      end
      interface ::User::_Query
        def where: () -> ::User::_Query
      end
      module ::ActiveRecord
      end
    RBS
    text = PortableCoreExt.declare(signature)
    assert_includes text, "class ::Object\n  def blank?: () -> bool\nend\n"
    assert_includes text, "class ::String\n  def html_safe: () -> ::ActiveSupport::SafeBuffer\nend\n"
    assert_includes text, "class ::ActiveSupport::SafeBuffer < ::String\nend\n"
    assert_includes text, "interface ::User::_Query\n  def blank?: () -> bool\n  def present?: () -> bool\n"
    assert_equal({ accepted: 13, rejected: 6 }, PortableCoreExt.probe(text))
  end

  def test_skips_a_method_the_signature_already_declares
    signature = "class ::Object\n  def present?: () -> bool\nend\n"
    text = PortableCoreExt.declare(signature)
    assert_equal 1, text.scan("class ::Object\n  def present?: () -> bool").size
    assert_includes text, "class ::Object\n  def blank?: () -> bool\nend\n"
  end
end

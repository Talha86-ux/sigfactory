# frozen_string_literal: true

require "test_helper"
require "sigfactory/literal"
require "sigfactory/assigned"
require "sigfactory/outline"

class LiteralTest < Minitest::Test
  def test_symbol
    assert_equal :price, Sigfactory::Literal.symbol("price")
    assert_equal :"café", Sigfactory::Literal.symbol("café")
    bytes = Sigfactory::Literal.symbol("\xFF\xD8\xFF")
    assert_equal Encoding::BINARY, bytes.encoding
    refute_equal :"\u00FF", bytes
  end

  def test_pattern
    assert_equal "a\\.b", Sigfactory::Literal.pattern("a.b")
    assert_match Regexp.new("\\A#{Sigfactory::Literal.pattern("\xFF")}\\z"), "anything"
  end
  # The text an app held: Assigned's scan of every literal raised on it.
  SNIFF = <<~'RUBY'
    class Sniff
      JPEG = "\xFF\xD8\xFF".b
      def initialize = @seen = { "\xFF" => 1 }
      def other(head) = head.__send__("\xFF")
      def fetched = instance_variable_get("\xFF")
      alias_method "\xFF", :other
      define_method("\xFE") { 1 }
    end
  RUBY

  def test_scans_read_literals_of_invalid_bytes
    Sigfactory::Assigned::Code.new({ "sniff.rb" => SNIFF })
    names = Sigfactory::Outline.of(SNIFF).flat_map { _1.defined_methods.map(&:name) }
    assert_includes names, "other"
    assert names.all?(&:valid_encoding?)
  end
end

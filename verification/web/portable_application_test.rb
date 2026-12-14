# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_application"

class PortableApplicationTest < Minitest::Test
  def test_declares_the_other_methods_untyped_and_skips_operators
    lines = PortableApplication.untyped(%w[root logger == [] application logger], %w[application], "self.").lines
    assert_equal ["  def self.logger: #{PortableApplication::UNTYPED}\n", "  def self.root: #{PortableApplication::UNTYPED}\n"], lines
  end
end

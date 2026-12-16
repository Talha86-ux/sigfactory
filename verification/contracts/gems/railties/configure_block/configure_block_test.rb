# frozen_string_literal: true

# A changed argument or receiver must invalidate the observation.
require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "configure_block"

class ConfigureBlockTest < Minitest::Test
  include Contracts::ContractCase

  SOURCES = { "lib/rails/railtie.rb" => { gem: "railties-0.0.0", sha256: "a" * 64 } }.freeze
  SEEN = { receiver: true, argument: true, once: true }.freeze

  def test_the_gem_alone_knows_which_class_to_write
    before = "class ::Parcel\nend\n"
    text, = written("configure_block", text: before, sources: SOURCES, seen: SEEN)
    assert_equal before, text
    SEEN.each_key do |key|
      assert_raises(RuntimeError) { written("configure_block", sources: SOURCES, seen: SEEN.merge(key => false)) }
    end
  end
end

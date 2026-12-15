# frozen_string_literal: true

# Exercise platform selection on a shop lock without contacting RubyGems.
require "minitest/autorun"
require "hegel"
require_relative "boot_lock"

class BootLockTest < Minitest::Test
  include Hegel::Syntax::Methods

  LOCK = <<~LOCK
    GEM
      remote: https://rubygems.org/
      specs:
        shop (1.0)
        shop (1.0-x86_64-linux)

    PLATFORMS
      ruby
      x86_64-linux

    DEPENDENCIES
      shop

    CHECKSUMS
      shop (1.0-x86_64-linux) sha256=#{"a" * 64}

    BUNDLED WITH
       4.0.13
  LOCK

  def test_keeps_the_native_checksum_and_adds_only_the_missing_source_checksum
    result = BootLock.complete(LOCK) do |name, version, platform|
      assert_equal %w[shop 1.0 ruby], [name, version, platform]
      "b" * 64
    end
    assert_equal LOCK.sub("CHECKSUMS\n", "CHECKSUMS\n  shop (1.0) sha256=#{"b" * 64}\n"), result
    assert_equal result, BootLock.complete(result) { flunk }
  end

  def test_refuses_a_missing_digest
    assert_raises(RuntimeError) { BootLock.complete(LOCK) { "" } }
  end

  def test_completing_a_lock_twice_never_needs_another_lookup
    Hegel.test(test_cases: 50, seed: 7) do |tc|
      version = tc.draw(integers(min_value: 1, max_value: 999)).to_s
      lock = LOCK.gsub("1.0", "#{version}.0")
      digest = tc.draw(integers(min_value: 0, max_value: 65535)).to_s(16).rjust(64, "0")
      result = BootLock.complete(lock) { digest }
      assert_equal lock.lines, result.lines.reject { _1.end_with?("sha256=#{digest}\n") }
      assert_equal result, BootLock.complete(result) { flunk }
    end
  end
end

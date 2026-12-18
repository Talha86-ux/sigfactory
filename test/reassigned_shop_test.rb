# frozen_string_literal: true

require "test_helper"

# On the booted shop with types from bodies on: the checker keeps a local
# at the type of its first write past a write in a block, and reports
# nothing, so a result, an instance variable, and a parameter that read it
# would be typed nil. Each stays untyped.
class ReassignedShopTest < Minitest::Test
  PICK = <<~RUBY
    class LastPick
      NAMES = %w[first second].freeze

      def initialize
        found = nil
        NAMES.each { |item| found = item }
        @kept = found
      end

      def last
        found = nil
        NAMES.each { |item| found = item }
        found
      end

      def keep
        found = nil
        NAMES.each { |item| found = item }
        store(found)
        NAMES.size
      end

      def picked
        found = nil
        %w[a b].each { |name| found = name }
        found
      end

      def joined
        text = ""
        %w[a b].each { |name| text += name }
        text
      end

      private

      def store(value)
        value
      end
    end
  RUBY

  def test_a_local_written_again_in_a_block_types_nothing
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/models/last_pick.rb", PICK)
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, out + err

      written = File.read(File.join(dir, "sig/sigfactory/last_pick.rbs"))
      # Without the rule the run wrote `@kept: nil`, `-> nil` for last, and
      # `(nil value)` for store.
      refute_includes written, "@kept: nil"
      assert_includes written, "def last: () ?{ (?) -> untyped } -> untyped"
      assert_includes written, "private def store: (untyped value)"
      # A String written over a nil keeps the def untyped: the checker
      # took no write of it as nil.
      assert_includes written, "def picked: () ?{ (?) -> untyped } -> untyped"
      # Every write of `text` is a String, the type of its first write, so
      # the checker's type stands. scarp 0.3.0 reports no write of a local,
      # so with it the def stays untyped.
      joined = Sigfactory::ScarpProject.available? ? "untyped" : "::String"
      assert_includes written, "def joined: () ?{ (?) -> untyped } -> #{joined}"
    end
  end
end

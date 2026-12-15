# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# With types from bodies on, sigfactory rbs writes the signatures, asks the
# checker what type it gives each body of the app's own methods and each
# value written to an instance variable, and writes again until nothing
# changes. The classes here are invented; the shop boots with them. The
# test passes with each checker: CI runs scarp, and SIGFACTORY_CHECKER=steep
# runs Steep.
class TypesFromBodiesTest < Minitest::Test
  TAGS = <<~RUBY
    class ShelfTag
      # Each method of the chain gets its type one round after the one it
      # calls.
      def first = second
      def second = third
      def third = "tag"

      def size = @size ||= 3

      def label = "tag"

      def kind = "shelf"

      # The checker picks the first overload of Array that an untyped
      # argument fits, the one for nil.
      def names(value) = Array(value)

      def untagged? = third.nil?

      # The checker joins an untyped branch and nil into nil.
      def size_of(value) = (value.size if value)
    end
  RUBY

  GIFT = <<~RUBY
    class GiftTag < ShelfTag
      def label = :gift

      def kind = "gift"
    end
  RUBY

  # The text of the signature line that sigfactory writes for the method.
  def line_of(text, name) = text.lines.find { _1.match?(/\A\s*def #{Regexp.escape(name)}: /) }.to_s.strip

  def test_the_rounds_type_the_bodies_until_nothing_changes
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/models/shelf_tag.rb", TAGS)
      Probe.write(dir, "app/models/gift_tag.rb", GIFT)
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")

      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      # The chain settles in three rounds that change a type, and a fourth
      # that changes none.
      assert_includes out, "from their bodies in 4 rounds"

      shelf = File.read(File.join(dir, "sig/sigfactory/shelf_tag.rbs"))
      %w[first second third].each { assert_match(/-> ::String\z/, line_of(shelf, _1)) }
      assert_match(/-> ::Integer\z/, line_of(shelf, "size"))
      # The one read of @size is the one that writes it, so it needs no nil.
      assert_includes shelf, "  @size: ::Integer\n"
      # The family agrees on kind and not on label.
      assert_match(/-> ::String\z/, line_of(shelf, "kind"))
      assert_match(/-> untyped\z/, line_of(shelf, "names"))
      assert_match(/-> bool\z/, line_of(shelf, "untagged?"))
      assert_match(/-> untyped\z/, line_of(shelf, "size_of"))
      assert_match(/-> untyped\z/, line_of(shelf, "label"))
      gift = File.read(File.join(dir, "sig/sigfactory/gift_tag.rbs"))
      assert_match(/-> ::String\z/, line_of(gift, "kind"))
      assert_match(/-> untyped\z/, line_of(gift, "label"))

      results = File.read(File.join(dir, Sigfactory::Workspace::RESULTS))
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal [0, ""], [status, out], err
      assert_equal results, File.read(File.join(dir, Sigfactory::Workspace::RESULTS)), "a run with nothing changed asks the checker nothing"

      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status, err
      assert_includes out, "ShelfTag method label: the methods of its family (::GiftTag, ::ShelfTag) do not all get one result type, so sigfactory leaves its result untyped"

      # A change to a checked file asks again.
      Probe.write(dir, "app/models/shelf_tag.rb", TAGS.sub('def third = "tag"', "def third = 3"))
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      assert_includes out, "from their bodies in 4 rounds"
      assert_match(/-> ::Integer\z/, line_of(File.read(File.join(dir, "sig/sigfactory/shelf_tag.rbs")), "first"))
    end
  end

  def test_with_types_from_bodies_off_the_signatures_stay_as_the_skeleton_writes_them
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/models/shelf_tag.rb", TAGS)
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      refute_includes out, "from their bodies"
      assert_match(/-> untyped\z/, line_of(File.read(File.join(dir, "sig/sigfactory/shelf_tag.rbs")), "third"))
      refute File.exist?(File.join(dir, Sigfactory::Workspace::RESULTS))
    end
  end
end

# frozen_string_literal: true

require "test_helper"

class GeneratedReaderShopTest < Minitest::Test
  CARD = <<~RUBY
    class ContactCard
      attr_reader :label
      alias title label

      def label=(candidate)
        if ::String === candidate
          @label = candidate
        end
      end

      def display
        label&.upcase
      end

      def submit
        self.label = "web"
      end
    end
  RUBY

  def test_a_reader_can_observe_nil_before_the_first_successful_write
    scope = Module.new
    scope.module_eval(CARD)
    card = scope.const_get(:ContactCard).new
    assert_nil card.label
    card.label = 1
    assert_nil card.title
    card.submit
    assert_equal "WEB", card.display

    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/models/contact_card.rb", CARD)
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, out + err
      written = File.read(File.join(dir, "sig/sigfactory/contact_card.rbs"))
      assert_includes written, "@label: ::String | nil"
      assert_includes written, "def label: () ?{ (?) -> untyped } -> (::String | nil)"
      assert_includes written, "def title: () ?{ (?) -> untyped } -> (::String | nil)"
    end
  end
end

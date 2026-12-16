# Check the receiver inside a shop macro. The class calling the macro
# may share its source with a class that has no name.
require_relative "test_helper"

class InstalledMethodsTest < Minitest::Test
  PATH = "app/models/concerns/packed.rb"
  SOURCE = <<~APP
    module Packed
      extend ActiveSupport::Concern
      class_methods do
        def pack(reader)
          define_method :label do
            send(reader)
          end
          define_method :stamp do
            label
          end
          define_method :parcel do
            stamp
            no_such_carton
          end
          private :stamp, :parcel, :label
        end
      end
    end
  APP

  def with_macro(extra = "")
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, PATH), SOURCE)
      customer = File.join(dir, "app/models/customer.rb")
      File.write(customer, File.read(customer).sub(/^class Customer < ApplicationRecord$/) do |line|
        "#{line}\n  include Packed\n  pack :email\n  #{extra}"
      end)
      yield dir
    end
  end

  def owners(dir)
    Sigfactory::Facts.load(File.join(dir, ".sigfactory/facts.json")).installations
  end

  def test_the_installed_instance_can_call_its_private_methods
    with_macro do |dir|
      status, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal 1, status, err
      assert_equal ["Customer"] * 3, owners(dir).values
      lines = out.lines.grep(/packed\.rb/)
      assert_equal 1, lines.size, out
      assert_includes lines.first, "no_such_carton"
    end
  end

  def test_an_anonymous_second_owner_rules_out_the_named_one
    with_macro("@another = Class.new { include Packed; pack :name }") do |dir|
      status, out, err = Shop.sigfactory(dir, "facts")
      assert_equal 0, status, out + err
      assert_empty owners(dir)
    end
  end
end

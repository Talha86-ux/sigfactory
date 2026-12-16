# frozen_string_literal: true

# A spec can use its own root value without teaching another file that
# the name exists. Nothing here loads the spec or assumes a value type.
require "test_helper"
require "sigfactory/workspace"

class SpecConstantsTest < Minitest::Test
  FILE = "spec/orders_spec.rb"
  SOURCE = "SHOP_LABEL = 'parcel'\nSHOP_LABEL\n"

  def test_only_the_spec_that_sets_the_name_can_use_it
    Dir.mktmpdir do |root|
      Dir.mkdir(File.join(root, "spec"))
      File.write(File.join(root, FILE), SOURCE)
      workspace = Sigfactory::Workspace.new(root)
      off = Shop.facts.with(check_tests: true)
      refute_includes workspace.with_checked(off, [FILE], Shop.declarations).constants, "SHOP_LABEL"
      on = off.with(spec_constants: true)
      found = workspace.with_checked(on, [FILE], Shop.declarations)
      assert_includes found.constants, "SHOP_LABEL"
      assert_empty Probe.check(SOURCE, facts: found)
      assert Probe.check(SOURCE, facts: off).any? { _1.message.include?("SHOP_LABEL") }
      File.write(File.join(root, "app.rb"), "SHOP_LABEL\n")
      refute_includes workspace.with_checked(on, [FILE, "app.rb"], Shop.declarations).constants, "SHOP_LABEL"
    end
  end

  def test_other_bindings_and_early_reads_stay_unknown
    ["SHOP_LABEL\n#{SOURCE}", "SHOP_LABEL = 1 if available\nSHOP_LABEL",
     "#{SOURCE}SHOP_LABEL = 2", "#{SOURCE}Object.const_set(key, 2)",
     "#{SOURCE}module Packing\n SHOP_LABEL\nend", "#{SOURCE}::SHOP_LABEL",
     "Parcel = Data.define(:name)\nParcel.new(1)", "Box = ::Struct.new(:item)\nBox.new(1)",
     "SHOP_LABEL = SHOP_LABEL\nSHOP_LABEL", "#{SOURCE}BEGIN { SHOP_LABEL }"].each do |text|
      index = Sigfactory::SpecConstants.new
      index.read(FILE, text)
      assert_empty index.names, text
    end
  end
end

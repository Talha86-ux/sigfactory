# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_association_extensions"

class PortableAssociationExtensionsTest < Minitest::Test
  def modules(body, reserved = [])
    files = { "app/models/parcel_listing.rb" => "module ParcelListing\n#{body}\nend" }
    PortableAssociationExtensions.modules(files, reserved)
  end

  def test_only_infers_pure_additions
    methods = modules('def heading = "Parcel list"').fetch("ParcelListing").fetch(:methods)
    assert_equal [{ name: "heading", type: "::String", line: 2 }], methods
    assert_empty modules("def where = 1", ["where"])
    assert_empty modules("def heading = lookup")
    assert_empty modules("def heading = 1\ndef heading = 2")
  end
end

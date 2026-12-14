# frozen_string_literal: true

require "minitest/autorun"
require_relative "../application/portable"

class PortableParametersTest < Minitest::Test
  def test_ordinary_controller_ancestry
    files = {
      "app/controllers/application_controller.rb" => "class ApplicationController < ActionController::Base; end",
      "app/controllers/parcels_controller.rb" => "class ParcelsController < ApplicationController; end",
      "app/models/parcel.rb" => "class Parcel < ApplicationController; end",
      "app/controllers/misc.rb" => "class OtherController < SomethingElse; end"
    }
    rows = PortableParameters.controllers(files)
    assert_equal [["ApplicationController", "ActionController::Base"], ["ParcelsController", "ApplicationController"]],
                 rows.map { _1.values_at(:owner, :parent) }
  end

  def test_archived_scalar_table_requires_an_exact_match
    list = PortableParameters::SCALARS.map { "  #{_1}," }.join("\n")
    source = "BEGIN_MARKER\nPERMITTED_SCALAR_TYPES = [\n#{list}\n]\n"
    path = "lib/action_controller/metal/strong_parameters.rb"
    proof = PortableParameters.source_evidence(path, source, ["BEGIN_MARKER"], "actionpack-example")
    assert_equal [1], proof[:lines]
    # The certificate hands Lean the table as this read gave it.
    assert_equal PortableParameters::SCALARS, proof[:table]
    refute PortableParameters.source_evidence("lib/other.rb", source, ["BEGIN_MARKER"], "actionpack-example").key?(:table)
    assert_nil PortableParameters.source_evidence(path, source.sub("  Numeric,", "  Object,"), ["BEGIN_MARKER"], "actionpack-example")
  end
end

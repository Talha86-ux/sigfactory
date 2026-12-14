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
end

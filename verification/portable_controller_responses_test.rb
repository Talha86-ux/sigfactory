# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_controller_responses"

class PortableControllerResponsesTest < Minitest::Test
  TEMPLATE = <<~RUBY
    class ParcelsController < ActionController::Base
      private
      def finish
        respond_to do |format|
          format.html { redirect_to "/parcels" }
          format.turbo_stream { head :no_content }
        end
      end
    end
  RUBY

  def wrappers(source)
    files = { "app/controllers/parcels_controller.rb" => source }
    PortableControllerResponses.wrappers(files, PortableParameters.controllers(files), %w[html turbo_stream], ["parcel_path"])
  end

  def test_combines_return_types_from_each_format_and_preserves_visibility
    row = wrappers(TEMPLATE).fetch(0)
    assert_equal ["finish", "private", "::Integer | true", 7],
      row.values_at(:method, :visibility, :type, :annotation_line)
  end

  def test_leaves_unmodeled_registrations_and_effectful_path_arguments_unresolved
    originals = [
      TEMPLATE.sub("format.turbo_stream", "format.html"),
      TEMPLATE.sub("format.turbo_stream { head :no_content }", "format.turbo_stream"),
      TEMPLATE.sub("format.turbo_stream", "format.xml"),
      TEMPLATE.sub('redirect_to "/parcels"', 'redirect_to parcel_path(load_record)')
    ]
    originals.each { assert_empty wrappers(_1) }
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_cookie_writers"

class PortableCookieWritersTest < Minitest::Test
  CONTROLLER = "app/controllers/parcels_controller.rb"
  ISSUER = <<~RUBY
    class ParcelsController < ActionController::Base
      def ticket
        value = cookies.signed[:ticket]
        if value.blank?
          value = SecureRandom.hex(8)
          cookies.permanent.signed["ticket"] = value
        end
        value
      end
    end
  RUBY

  def candidates(extra = {})
    files = { CONTROLLER => ISSUER }.merge(extra)
    PortableCookieWriters.audit(files, PortableParameters.controllers(files)).fetch(:candidates)
  end

  def test_records_the_current_writer_and_conditional_return
    row = candidates.fetch(0)
    assert_equal ["ticket", 8, 1, true, "::String"],
      row.values_at(:key, :bytes, :observed_writers, :single_audited_writer, :return_type_under_assumptions)
  end

  def test_an_additional_writer_or_escape_disables_the_condition
    extra_write = { "app/services/legacy.rb" => "cookies.signed[:ticket] = 42" }
    borrowed_jar = { "app/services/borrow.rb" => "jar = cookies.signed; jar[:ticket] = 42" }
    dynamic_key = { "app/services/key.rb" => "cookies.signed[key] = 42" }
    [extra_write, borrowed_jar, dynamic_key].each do |extra|
      row = candidates(extra).fetch(0)
      refute row.fetch(:single_audited_writer)
      assert_nil row.fetch(:return_type_under_assumptions)
    end
  end
end

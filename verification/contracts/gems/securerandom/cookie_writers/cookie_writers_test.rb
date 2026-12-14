# frozen_string_literal: true

# The audit of the cookie writer contract on made-up controllers, and that
# the contract writes nothing when no conformance ran, when its conformance
# found other files loaded than the ones it stands on, or when the
# bundle's Ruby had another formatter.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "cookie_writers"

class CookieWritersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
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
    Contracts::CookieWriters.audit(files, PortableParameters.controllers(files)).fetch(:candidates)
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

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("cookie_writers", text: BEFORE)
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/securerandom.rb of securerandom-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }], written("cookie_writers", text: BEFORE, observations: { unresolved: reason })
  end
  # A made-up plan, for a run with no lock and no archives.
  PLAN = { lock: "0" * 64, sources: { "lib/securerandom.rb" => { gem: "securerandom-0.0.0", sha256: "f" * 64 } } }.freeze
  module MadeUpPlan
    def plan(_lock, _cache) = PLAN
  end
  Contracts::CookieWriters.singleton_class.prepend(MadeUpPlan)

  def test_another_formatter_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "missing formatter conformance" }],
      written("cookie_writers", text: BEFORE, observations: PLAN.merge(seen: { hex: nil }))
  end
end

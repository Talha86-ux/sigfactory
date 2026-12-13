# frozen_string_literal: true

# Reject incomplete traces, extra readers and transitions without
# an observation. These tests require neither Rails nor a database.
require "minitest/autorun"
require_relative "selections"
require_relative "selection_certificates"

class SelectionsTest < Minitest::Test
  def observation(state)
    columns = Selections::STATES.fetch(state)
    { "columns" => columns, "id_missing" => state != "full",
      "readers" => { "status" => state != "total", "total" => state != "status" } }
  end

  def rows
    Selections::STATES.keys.product(Selections::OPS).map do |state, op|
      { "state" => state, "op" => op, "before" => observation(state),
        "after" => observation(Selections.step(state, op)) }
    end
  end

  def test_default_and_explicit_projections_differ
    assert_equal "total", Selections.step("full", %w[select total])
    assert_equal "both", Selections.step("both", %w[select total])
    assert_equal "status", Selections.step("both", %w[reselect status])
    assert_equal "status", Selections.step("status", %w[joins customer])
    assert_raises(RuntimeError) { Selections.step("total", %w[joins coupon]) }
  end

  def test_incomplete_evidence
    assert_raises(RuntimeError) { Selections.render(rows.drop(1)) }
    altered = rows
    altered.first["after"]["readers"]["total"] = true
    assert_raises(RuntimeError) { Selections.render(altered) }
    assert_raises(RuntimeError) { Selections.render(rows.drop(1) + [rows.last]) }
  end

  def test_reparse
    rbs = Selections.render(rows)
    assert_equal 24, SelectionCertificates.render(rbs, rows).scan("theorem").size
    extra = rbs.sub("interface ::Order::_RowStatus", "interface ::Order::_RowStatus\n  def total: () -> ::Money[::Integer]")
    assert_raises(RuntimeError) { SelectionCertificates.render(extra, rows) }
    broken = rbs.sub("(:customer)", "(:unknown)")
    assert_raises(KeyError) { SelectionCertificates.render(broken, rows) }
  end
end

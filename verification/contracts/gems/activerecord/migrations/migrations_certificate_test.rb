# frozen_string_literal: true

# Lean holds what the conformance saw of a migration and a schema file in
# the shop to the model. Each change below takes one answer away, and
# Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "migrations"

class MigrationsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::Migrations
  SEEN = CONTRACT::SEEN

  def certify(**changed)
    parts = changed.to_h { |key, value| [key.to_s, SEEN.fetch(key.to_s).merge(value)] }
    certified("migrations", report: { "observations" => SEEN.merge(parts) }, signatures: "")
  end

  def test_lean_holds_the_migration_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a create_table block that got the abstract definition" => { tables: { "create_table" => "ActiveRecord::ConnectionAdapters::TableDefinition" } },
      "an old migration's change that got another class" => { tables: { "reverted_change_table" => "ActiveRecord::Migration::CommandRecorder" } },
      "a statement the migration defined itself" => { statements: { "defined" => true } },
      "a statement sent elsewhere than the connection" => { statements: { "sent_to" => "ActiveRecord::Migration::DefaultStrategy" } },
      "a define whose self was no Current" => { schema: { "current" => false } }
    ) { |**changed| certify(**changed) }
  end

  def test_a_block_the_conformance_did_not_run_stops_the_certificate
    assert_raises(KeyError) do
      certified("migrations", report: { "observations" => SEEN.merge("tables" => SEEN["tables"].except("old_create_table")) }, signatures: "")
    end
  end
end

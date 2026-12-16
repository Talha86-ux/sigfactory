# frozen_string_literal: true

# What the migration contract does on a made-up run: it notes the adapter
# the application settles and leaves the signatures as they are, since the
# gem ships the types; the checker holds the uses its examples name; and it
# stops when no conformance ran or the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "migrations"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../pipeline/chain"

class MigrationsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Note\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/active_record/migration.rb" => { gem: "activerecord-0.0.0", sha256: "f" * 64 } }.freeze
  TABLES = [{ "definition" => "ActiveRecord::ConnectionAdapters::SQLite3::TableDefinition", "table" => "ActiveRecord::ConnectionAdapters::Table" }].freeze
  SEEN = Contracts::Migrations::SEEN.transform_keys(&:to_sym)

  def facts(tables) = { "expansions" => { "migration_statements" => [{ "statement" => "add_column" }], "migration_tables" => tables } }

  def test_the_adapter_is_noted_and_the_signatures_stay
    text, report = written("migrations", text: BEFORE, sources: SOURCES, seen: SEEN, app_facts: facts(TABLES))
    assert_equal BEFORE, text
    assert_equal [1, TABLES], report.values_at(:statements, :tables)
  end

  def test_the_checker_holds_the_uses_of_the_examples
    # The contract adds nothing to the signatures, since the gem ships
    # the types, so the probe is asked as if it had written.
    text, report = written("migrations", text: BEFORE, sources: SOURCES, seen: SEEN, app_facts: facts(TABLES))
    assert_equal 2, Contracts::Migrations.probe(text, report.merge(written: true))
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("migrations", text: BEFORE)
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = SEEN.merge(tables: SEEN[:tables].merge("change_table" => "ActiveRecord::ConnectionAdapters::SQLite3::TableDefinition"))
    assert_raises(RuntimeError) { written("migrations", text: BEFORE, sources: SOURCES, seen:, app_facts: facts(TABLES)) }
  end
end

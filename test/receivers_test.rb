# frozen_string_literal: true

require "test_helper"
require "sigfactory/receivers"

# Whether a write by one class or module can land on the object a reader
# of another one reads, from what the caller knows of the hierarchy. A
# write is left out only where the hierarchy shows it lands elsewhere.
class ReceiversTest < Minitest::Test
  def hierarchy(parents: {}, modules: [], mixins: {}, closed: [], open: [])
    Sigfactory::Receivers.hierarchy(parents:, modules: modules.to_set, mixins:, closed: closed.to_set, open: open.to_set)
  end

  def shared?(hierarchy, reader, writer) = Sigfactory::Receivers.shared?(hierarchy, reader, writer)

  def test_a_class_reader_shares_with_its_ancestors_and_descendants_only
    known = hierarchy(parents: { "Crate" => nil, "Box" => "Crate", "Tin" => "Box", "Jar" => "Crate" })
    assert shared?(known, "Box", "Crate")
    assert shared?(known, "Box", "Tin")
    assert shared?(known, "Box", "Box")
    refute shared?(known, "Box", "Jar")
  end

  def test_an_unknown_link_keeps_the_write
    known = hierarchy(parents: { "Box" => "Crate", "Jar" => "Lid" })
    assert shared?(known, "Box", "Jar")
    assert shared?(known, "Box", "Unknown")
  end

  def test_a_modules_code_runs_on_its_hosts
    known = hierarchy(parents: { "Box" => nil, "Jar" => nil, "Tin" => nil }, modules: %w[Sealer Labels],
                      mixins: { "Labels" => ["Sealer"], "Jar" => ["Labels"] })
    refute shared?(known, "Box", "Sealer")
    known = hierarchy(parents: { "Box" => nil, "Jar" => nil }, modules: %w[Sealer Labels],
                      mixins: { "Labels" => ["Sealer"], "Jar" => ["Labels"], "Box" => ["Labels"] })
    assert shared?(known, "Box", "Sealer")
  end

  def test_a_module_with_no_host_known_or_open_keeps_the_write
    known = hierarchy(parents: { "Box" => nil, "Jar" => nil }, modules: %w[Sealer], mixins: { "Jar" => ["Sealer"] })
    assert shared?(known, "Box", "Lonely")
    assert shared?(hierarchy(parents: { "Box" => nil }, modules: %w[Sealer]), "Box", "Sealer")
    open = hierarchy(parents: { "Box" => nil, "Jar" => nil }, modules: %w[Sealer], mixins: { "Jar" => ["Sealer"] }, open: %w[Sealer])
    assert shared?(open, "Box", "Sealer")
  end

  # A reader owned by a module runs on any class that mixes it in, so a
  # class's write is left out only when the class and every class below it
  # are closed and mix in only known modules other than the reader.
  def test_a_module_reader_shares_with_a_class_unless_the_class_is_closed_and_clear
    parents = { "Parse" => nil, "Note" => "Parse", "Record" => "Base" }
    clear = hierarchy(parents:, modules: %w[Tidy], mixins: { "Note" => ["Tidy"] }, closed: %w[Parse Note])
    refute shared?(clear, "Validations", "Parse")
    assert shared?(hierarchy(parents:, closed: %w[Parse]), "Validations", "Parse")
    assert shared?(hierarchy(parents:, closed: %w[Parse Note Record]), "Validations", "Record")
    assert shared?(hierarchy(parents:, closed: %w[Parse Note], mixins: { "Note" => ["Validations"] }), "Validations", "Parse")
    assert shared?(hierarchy(parents:, closed: %w[Parse Note], mixins: { "Note" => ["Unknown"] }), "Validations", "Parse")
    tidy = hierarchy(parents:, modules: %w[Tidy], mixins: { "Note" => ["Tidy"], "Tidy" => ["Validations"] }, closed: %w[Parse Note])
    assert shared?(tidy, "Validations", "Parse")
  end
end

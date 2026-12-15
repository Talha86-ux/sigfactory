# frozen_string_literal: true

# Holds the certificate of the polymorphic contract to what it is for: it
# accepts the readers the render writes after the contract, and refuses a
# polymorphic reader narrowed to one model, an inverse that yields
# another model, and a reader of an inverse whose key has no encoding,
# also for an owner with a long name. Each case runs `certify` and Lean
# on a made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require "json"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_scanned_model"
require_relative "polymorphic_associations"
require_relative "../../../../application/portable_models"

class PolymorphicAssociationsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::PolymorphicAssociations::SEEN.transform_keys(&:to_s)

  def files(owner)
    { "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base; end",
      "app/models/owner.rb" => "class #{owner} < ApplicationRecord\n  has_many :notes, as: :subject\nend",
      "app/models/note.rb" => "class Note < ApplicationRecord\n  belongs_to :subject, polymorphic: true\nend" }
  end

  def schema(table)
    "ActiveRecord::Schema.define do\n  create_table \"#{table}\" do |t|\n  end\n  create_table \"notes\" do |t|\n" \
      "    t.integer \"subject_id\"\n    t.string \"subject_type\"\n  end\nend\n"
  end

  # The signatures the render writes after the contract, and its report.
  def output(owner = "Owner", key_type = "::Integer?")
    table = "#{owner.gsub(/([a-z])([A-Z])/, '\1_\2').downcase}s"
    files, schema = files(owner), schema(table)
    report = Schema.scan(files, schema)
    report.fetch(:models).find { _1[:owner] == owner }.fetch(:columns).find { _1[:name] == "id" }[:type] = key_type
    models = PortableScannedModel.all(report.fetch(:models), files, schema)
    text, noted = written("polymorphic_associations", files:, models:, sources: {}, seen: SEEN)
    [PortableModels.render(report) + text, { rows: JSON.parse(JSON.generate(noted.fetch(:rows))) }]
  end

  def certify(text, report) = certified("polymorphic_associations", report:, signatures: text)

  def test_the_written_readers_are_accepted
    assert_equal [true, ""], certify(*output)
    assert_equal [true, ""], certify(*output("Owner", "::Owner::Id?"))
  end

  def test_a_reader_narrowed_or_another_element_is_refused
    text, report = output
    assert_raises(RuntimeError) { certify(text.sub("def subject: () -> ::ActiveRecord::Base?", "def subject: () -> ::Owner?"), report) }
    assert_raises(RuntimeError) { certify(text.sub("def find: () { (::Note) -> boolish } -> ::Note?", "def find: () { (::Owner) -> boolish } -> ::Owner?"), report) }
    text, report = output("Owner", "::Owner::Id?")
    assert_raises(RuntimeError) { certify(text.sub("class ::Owner < ::ApplicationRecord\n", "class ::Owner < ::ApplicationRecord\n  def notes: () -> untyped\n"), report) }
  end

  # An owner with a long name: the tag is the name, as Lean reads it.
  def test_a_long_owner_name_is_accepted
    owner = "Archived#{'Parcel' * 16}Owner"
    assert_operator owner.size, :>=, 100
    assert_equal [true, ""], certify(*output(owner))
  end
end

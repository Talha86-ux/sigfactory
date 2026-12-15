# frozen_string_literal: true

# What the contract says of made-up models: an integer column read with
# the money codec is a Money and carries the codec, a column read twice,
# a column that is no integer, or one whose reader the class body
# defines is left as the scan read it, and nothing is said without the
# application's codec or its conformance.

require "minitest/autorun"
require "tmpdir"
require_relative "../../../contract_case"
require_relative "money"
require_relative "../../../../models/portable_scanned_model"

class MoneyTest < Minitest::Test
  include Contracts::ContractCase

  CODEC = "class Money\nend\n"
  SCHEMA = <<~RUBY
    ActiveRecord::Schema[8.0].define(version: 1) do
      create_table "tickets", force: :cascade do |t|
        t.integer "fare"
        t.string "note"
      end
    end
  RUBY

  def files(body = "attribute :fare, Money::Type.new")
    {
      "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n",
      "app/models/money.rb" => CODEC,
      "app/models/ticket.rb" => "class Ticket < ApplicationRecord\n  #{body}\nend\n"
    }
  end

  def run_on(files, codec: CODEC, seen: true, typed_ids: false)
    models = PortableScannedModel.all(PortableSchema.scan(files.select { |path, _| path.start_with?("app/") }, SCHEMA).fetch(:models), files, SCHEMA)
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "app/models"))
      File.write(File.join(root, "app/models/money.rb"), codec) if codec
      observed = { codec: Digest::SHA256.hexdigest(CODEC) } if seen
      earlier = typed_ids ? { typed_ids: { written: true } } : {}
      text, report = written("money", files:, root:, models:, report: { contracts: earlier }, sources: {}, seen: observed)
      [text, report, models.find { _1.name == "Ticket" }]
    end
  end

  def test_a_money_column_is_a_money_and_carries_the_codec
    text, report, ticket = run_on(files)
    assert_equal [["Ticket", "fare", "::Money?", "(::Money | ::Integer)?"]], report.fetch(:fields).map { _1.values_at(:owner, :field, :read, :input) }
    fare = ticket.column("fare")
    assert_equal ["::Money?", "(::Money | ::Integer)?", :money], [fare.type, fare[:input_type], fare[:codec]]
    assert_equal PortableCustomAttributes.signatures + Contracts::Money::SIGNATURES, text
  end

  def test_the_typed_ids_wrote_the_attribute_declaration_first
    text, = run_on(files, typed_ids: true)
    assert_equal Contracts::Money::SIGNATURES, text
  end

  def test_a_column_named_again_or_of_another_kind_is_left_as_the_scan_read_it
    ["attribute :fare, Money::Type.new\n  attribute :fare, :integer", "attribute :fare, Money::Type.new\n  def fare = 1",
      "attribute :note, Money::Type.new"].each do |body|
      text, report, = run_on(files(body))
      assert_equal "", text
      assert_empty report.fetch(:fields, [])
    end
  end

  def test_nothing_is_said_without_the_codec_or_its_conformance
    [run_on(files, codec: nil), run_on(files, seen: false), run_on(files, codec: "class Money\n  # another\nend\n")].each do |text, report, ticket|
      assert_equal "", text
      assert report.key?(:unresolved)
      assert_nil ticket.column("fare").type
    end
  end
end

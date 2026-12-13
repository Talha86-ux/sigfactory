# frozen_string_literal: true

# Recheck the original source lines with their original lexical model.
# Negative probes are outside the recovered vocabulary, not necessarily
# rejected by the underlying dynamic Rails method.
require_relative "../../lib/sigfactory/scarp_project"
require "tmpdir"
require "json"
require "fileutils"

output = ARGV.fetch(0)
rows = JSON.parse(File.read("#{output}/app/dsl.json")).fetch("rows")
valid = rows.filter_map do |row|
  next unless row["signature"]
  file = File.expand_path("../../test/fixture/shop/#{row['site']}", __dir__)
  "class #{row['receiver']}; #{File.readlines(file).fetch(row['at'] - 1).strip}; end"
end
raise unless valid.size == 17
invalid = [
  "Order.attribute :customer_id, Order::Id.type",
  "Order.attribute :id, Customer::Id.type",
  "Order.attribute :total, :boolean",
  "Order.attribute :gift_wrap, Money::Type.new",
  "Order.belongs_to :customer, optional: true",
  "Order.belongs_to :coupon",
  "Order.belongs_to :coupon, optional: false",
  "Order.has_many :line_items, dependent: :unknown",
  "Order.alias_attribute :remark, :total",
  "Customer.has_many :comments, through: :orders",
  "Customer.has_many :line_items, as: :commentable",
  "LineItem.attribute :order_id, Customer::Id.type",
  "Comment.belongs_to :commentable, polymorphic: false",
  "ApplicationRecord.primary_abstract_class(:bad)"
]
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  Dir.glob("#{output}/{app,sig}/*.rbs").each { FileUtils.cp(_1, "#{dir}/sig") }
  File.write("#{dir}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "calls.rb"
    end
  STEEP
  File.write("#{dir}/calls.rb", (valid + invalid).join("\n"))
  project = Sigfactory::Project.open(dir)
  raise unless project.checked_files == ["calls.rb"]
  errors = project.diagnostics(untyped: true).map { |d, _| [d.line, d.id] }
  expected = (valid.size + 1..valid.size + invalid.size).to_a
  allowed = %w[Ruby::ArgumentTypeMismatch Ruby::UnresolvedOverloading Ruby::UnexpectedPositionalArgument
               Ruby::UnexpectedKeywordArgument Ruby::InsufficientKeywordArguments]
  raise errors.inspect unless errors.map(&:first).uniq.sort == expected && errors.all? { allowed.include?(_1.last) }
  puts "The type checker accepted #{valid.size} original DSL calls and rejected #{invalid.size} mutations."
end

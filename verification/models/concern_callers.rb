# frozen_string_literal: true

# Mutate calls in the bodies as well as on their direct and inherited hosts.
require_relative "../../lib/sigfactory/scarp_project"
require_relative "concerns"
require "tmpdir"
require "fileutils"

root = ARGV.fetch(0)
report = JSON.parse(File.read("#{root}/concerns.json"))
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  %w[sig/readers.rbs app/constructors.rbs key_models.rbs key_scopes.rbs conversions.rbs concerns.rbs].each do |path|
    FileUtils.cp("#{root}/#{path}", "#{dir}/sig")
  end
  File.write("#{dir}/Steepfile", "target :shop do\n  disable_collection\n  signature 'sig'\n  check 'app'\nend\n")
  File.write("#{dir}/sig/check.rbs", <<~RBS)
    class Hosts
      def customer: (Customer) -> String
      def coupon: (Coupon) -> String
      def gift: (GiftCoupon) -> String
      def order: (Order) -> String
      def count: () -> Integer
      def prefix: () -> top
      def wrong: (Customer) -> String
      def wrong_result: () -> String
      def wrong_prefix: () -> String
    end
  RBS
  paths = report.fetch("concerns").map do |row|
    path = row.fetch("path")
    code = File.read(File.join(__dir__, "../../test/fixture/shop", path))
    FileUtils.mkdir_p(File.dirname("#{dir}/#{path}"))
    File.write("#{dir}/#{path}", Concerns.annotate(code, row))
    path
  end
  File.write("#{dir}/app/calls.rb", <<~RUBY)
    class Hosts
      def customer(c) = c.label
      def coupon(c) = c.label
      def gift(c) = c.label
      def order(o) = o.tally
      def count = Order.printable_count
      def prefix = GiftCoupon.label_prefix
      def wrong(c) = c.tally
      def wrong_result = Order.printable_count
      def wrong_prefix = GiftCoupon.label_prefix
    end
    Customer.printable_count
    Order.newest_first
  RUBY
  check = lambda do
    project = Sigfactory::Project.open(dir)
    Concerns.configure(project)
    raise unless project.checked_files.sort == (paths + ["app/calls.rb"]).sort
    project.diagnostics(untyped: true).map { |d, _| [d.path, d.line, d.id] }.sort
  end
  expected = [8, 9, 10, 12, 13].map do |line|
    id = [9, 10].include?(line) ? "Ruby::MethodBodyTypeMismatch" : "Ruby::NoMethod"
    ["app/calls.rb", line, id]
  end
  result = check.call
  raise result.inspect unless result == expected
  paths.each do |path|
    file = "#{dir}/#{path}"
    original = File.read(file)
    changed = original.sub('model_name.human', 'model_name.typo').sub('#{id}', '#{email}')
                      .sub('printable.count', 'printable.unknown').sub('where(note:', 'where(missing:')
    raise unless changed != original
    File.write(file, changed)
  end
  extra = [["app/models/concerns/labelled.rb", 12, "Ruby::NoMethod"],
           ["app/models/concerns/labelled.rb", 15, "Ruby::NoMethod"],
           ["app/models/order/printable.rb", 11, "Ruby::InsufficientKeywordArguments"],
           ["app/models/order/printable.rb", 11, "Ruby::UnexpectedKeywordArgument"],
           ["app/models/order/printable.rb", 16, "Ruby::NoMethod"]]
  result = check.call
  raise result.inspect unless result == (expected + extra).sort
  puts "The type checker checked both concerns, six valid consumers and nine invalid cases."
end

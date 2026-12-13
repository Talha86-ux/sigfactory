# frozen_string_literal: true

# Run the real fixture through Rails and Minitest autorun. Capture the
# test-only method owners in this process, separate from application boot.
ENV["RAILS_ENV"] = "test"
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"
require "json"

file = ARGV.shift
raise unless Rails.env.test? && ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
# The in-memory schema has just been created. No migration subprocess
# can access this database, so avoid a second schema maintenance run.
ActiveRecord.maintain_test_schema = false
paths = %w[test/models/order_test.rb test/test_helper.rb]
events = []
trace = TracePoint.new(:b_call, :call, :return) do |event|
  next unless event.self.class.name == "OrderTest"
  if event.event == :b_call && event.path == Rails.root.join(paths.first).to_s
    events << { phase: event.method_id ? "test" : "setup", line: event.lineno, name: event.self.name }
  elsif event.event == :return && %i[regular assert_equal assert_empty].include?(event.method_id)
    events << { phase: event.method_id, name: event.self.name, result: event.return_value.class.name,
                assertions: event.self.assertions }
  end
end
require Rails.root.join("test/models/order_test").to_s

def origin(method, singleton: false)
  path, line = method.source_location
  gem = Gem.loaded_specs.values.find { path.start_with?("#{_1.full_gem_path}/") }
  raise unless gem
  { name: method.name, owner: singleton ? method.receiver.name : method.owner.name, singleton:,
    gem: gem.full_name, path: path.delete_prefix("#{gem.full_gem_path}/"), line:,
    parameters: method.parameters, digest: Digest::SHA256.file(path).hexdigest }
end

methods = [origin(OrderTest.method(:test)), origin(OrderTest.method(:setup)),
           origin(Time.method(:current), singleton: true), origin(Customer.method(:create!)),
           origin(Customer.new.orders.method(:create!))]
%i[assert assert_predicate assert_respond_to assert_equal assert_empty].each do |name|
  methods << origin(OrderTest.public_instance_method(name))
end
raise unless OrderTest.superclass == ActiveSupport::TestCase && ActiveSupport::TestCase.superclass == Minitest::Test
raise unless Time.current.instance_of?(ActiveSupport::TimeWithZone)
previous = Time.zone_default
begin
  Time.zone_default = nil
  raise unless Time.use_zone(nil) { Time.current.instance_of?(Time) }
ensure
  Time.zone_default = previous
end

probe = OrderTest.new("probe")
# assert_predicate checks include_all and uses __send__. A structural
# public-method interface is stricter than this implementation.
private_empty = Class.new do
  private
  def empty? = true
end.new
raise unless !private_empty.respond_to?(:empty?) && probe.assert_empty(private_empty) == true
trials = [[:assert_equal, 1, 1], [:assert_equal, 1, 1.0], [:assert_equal, 1, "1"], [:assert_equal, nil, nil],
          [:assert_empty, []], [:assert_empty, [1]], [:assert_empty, 42]].map do |args|
  before = probe.assertions
  result = begin
    raise unless probe.public_send(*args).equal?(true)
    true
  rescue Minitest::Assertion
    false
  end
  inputs = if args.first == :assert_equal
    { nil_expected: args[1].nil?, equal: args[1] == args[2] }
  else
    { responds: args[1].respond_to?(:empty?, true), empty: args[1].respond_to?(:empty?, true) && args[1].empty? }
  end
  { args:, inputs:, success: result, assertions: probe.assertions - before }
end
raise unless trials.map { _1[:success] } == [true, true, false, false, true, false, false]
digests = paths.to_h { [_1, Digest::SHA256.file(Rails.root.join(_1)).hexdigest] }

Minitest.after_run do
  trace.disable
  runs = events.group_by { _1.fetch(:name) }
  raise unless runs.size == 2 && runs.keys.sort == OrderTest.runnable_methods.sort
  runs.each_value do |steps|
    raise unless steps.take(3).map { _1[:phase] } == ["setup", :regular, "test"] && steps.size == 4
    raise unless steps[1][:result] == "Customer" && steps[3][:result] == "TrueClass"
  end
  raise unless runs.values.map { _1.last[:phase] }.sort == %i[assert_empty assert_equal]
  raise unless runs.values.sum { _1.last[:assertions] } == 3
  File.write(file, JSON.pretty_generate({ methods:, runs:, trials:, digests:, private_empty_accepted: true, environment: Rails.env }))
end
trace.enable(target_thread: Thread.current)

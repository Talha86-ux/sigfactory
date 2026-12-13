# frozen_string_literal: true

# Replay Lean's outcomes against the actual update stack in an isolated
# database. Check the committed fixture RBS separately from persistence.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "rbs"
require "rbs/test"
raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!

customer = Customer.create!(name: "Rollback")
decls = RBS::Parser.parse_signature(Rails.root.join("sig/sigfactory/order.rbs").read).last
record = decls.find { _1.name.to_s == "::Order::_Record" }
checker = RBS::Test::TypeCheck.new(self_class: Order, builder: RBS::DefinitionBuilder.new(env: RBS::Environment.new),
                                   sample_size: 1, unchecked_classes: [])
actions = { "update" => ->(o) { o.update(note: "new") }, "update!" => ->(o) { o.update!(note: "new") },
            "paid!" => ->(o) { o.paid! }, "toggle!" => ->(o) { o.toggle!(:gift_wrap) } }
phases = %w[success abort before_update after_update before_commit after_commit]
seen = []
values = Hash.new { |h, k| h[k] = [] }
STDIN.each_line do |line|
  name, phase, expected, persisted = line.split
  raise unless phases.include?(phase) && %w[true false].include?(persisted)
  action = actions.fetch(name)
  original = Order.create!(customer:, total: Money.new(42), note: "old")
  model = Class.new(Order)
  case phase
  when "success" then nil
  when "abort" then model.before_update { throw :abort }
  else model.public_send(phase) { raise ActiveRecord::Rollback }
  end
  order = model.find(original.id)
  # A dirty stored marker also tracks saves of the virtual toggle attribute.
  order.note = "new" if %w[paid! toggle!].include?(name)
  actual = begin
    value = action.call(order)
    values[name] << value
    value.inspect
  rescue ActiveRecord::RecordNotSaved
    "raised"
  end
  raise "Wrong status for #{name} #{phase}: #{actual}" unless actual == expected
  saved = original.reload.note == "new"
  raise "Wrong stored value for #{name} #{phase}" unless saved.to_s == persisted
  raise unless original.paid? == saved if name == "paid!"
  seen << [name, phase]
end
raise unless seen.tally == actions.keys.product(phases).tally
actions.each_key do |name|
  member = record.members.grep(RBS::AST::Members::MethodDefinition).find { _1.name.to_s == name }
  member.overloads.each do |overload|
    type = overload.method_type.type.return_type
    [true, false, nil, 1].each do |v|
      raise "Wrong RBS for #{name}: #{type}" unless checker.value(v, type) == values.fetch(name).include?(v)
    end
  end
end
puts "Verified #{seen.size} Rails updates, commit outcomes and generated status types."

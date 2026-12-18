# frozen_string_literal: true
require_relative "lock_yield"
require "active_record"
require "sqlite3"

ActiveRecord::Base.establish_connection(adapter:"sqlite3",database:":memory:")
ActiveRecord::Base.connection.create_table(:lock_parents)
class LockParent < ActiveRecord::Base
end
class LockChild
  attr_accessor :parent

  def guarded(&blk)
    parent.with_lock(&blk)
  end

  def around
    guarded { yield }
  end
end
child = LockChild.new
begin
  child.around { raise "unexpected yield" }
  raise "unexpected normal return"
rescue NoMethodError => e
  raise unless e.name == :with_lock && e.receiver.nil?
end
child.parent = LockParent.create!
raise unless child.around { false } == false
raise unless child.around { :ok } == :ok
raise unless child.around { raise ActiveRecord::Rollback }.nil?
LockParent.transaction do
  raise unless child.around { raise ActiveRecord::Rollback }.nil?
end
begin
  child.around { raise ArgumentError }
  raise "exception lost"
rescue ArgumentError
end
parse = ->(s) { Prism.parse(s).value.statements.body.first }
raise unless LockYield.project(parse.call("def f(&b); parent.with_lock(&b); end")) == "parent"
raise if LockYield.project(parse.call("def f(&b); parent.with_lock(&other); end"))
raise if LockYield.callback(parse.call("def f; guarded { yield 1 }; end"))
raise if LockYield.callback(parse.call("def f; guarded { break 1; yield }; end"))
puts "lock yield OK #{ActiveRecord.version}"
require "rbs"
members = RBS::Parser.parse_signature("module M\n def flag: () -> bool\nend").last.first.members
base = {["M","instance","flag"]=>members}
guard = ->(body) { LockYield.guarded(parse.call("def f; guarded { #{body} }; end"),"M",base) }
raise unless guard.call("flag if valid?")[:result] == "bool?"
raise unless guard.call("flag unless invalid?")[:result] == "bool?"
raise if guard.call("if valid?; flag; else; 1; end")
raise if guard.call("break 1; flag if valid?")
raise if guard.call("other.flag if valid?")
base.clear
raise if guard.call("flag if valid?")
puts "guarded lock OK"

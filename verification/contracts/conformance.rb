# frozen_string_literal: true

# The form of a conformance: the part of a contract that runs the gems of a
# booted application and stops the run when they differ from the contract's
# Lean model.
#
#     require_relative "../../../conformance"
#
#     Contracts::Conformance.run("stamp_reader", database: :memory) do |check|
#       check.table(:stamps) { |t| t.string :label }
#       stamp = Class.new(ActiveRecord::Base) { self.table_name = "stamps" }
#       check.cases("blank" => "", "text" => "ink") do |_key, label|
#         check.observing { stamp.new(label:).label.empty? ? "empty" : "text" }
#       end
#       check.holds("a new stamp has no id") { stamp.new.id.nil? }
#     end
#
# It runs in the root of the application and in the application's bundle,
# which may hold neither rbs nor steep. So this file loads the standard
# library and the application, and nothing else of sigfactory.
#
# Its one argument is the file of cases that the model printed. A case is
# a line: the words of its key, then the words the model expects. The
# conformance names an input for each key, so a case the conformance does
# not know and a key the model does not print both stop the run.

module Contracts
  class Conformance
    # Boots the application, runs the block, and prints how many checks
    # matched. With `database: :memory` the application's database is a new
    # one in memory, the one place a conformance may write rows.
    def self.run(name, database: nil, cases: ARGV[0], &block)
      raise "A conformance's database is :memory or none, not #{database.inspect}" unless [nil, :memory].include?(database)
      ENV["DATABASE_URL"] = "sqlite3::memory:" if database
      require File.expand_path("config/environment")
      check = new(name, cases, database)
      block.call(check)
      puts "#{check.count} #{name} checks matched the application's gems"
    end

    attr_reader :count

    def initialize(name, cases, database)
      @name = name
      @cases = cases
      @database = database
      @count = 0
    end

    # Runs the block where the run evidence notes each method of a gem that
    # runs. A call of the method a contract reads belongs in such a block, so
    # the evidence says this conformance observed it.
    def observing(&)
      defined?(RunEvidence) ? RunEvidence.observing(&) : yield
    end

    # A table of the conformance's own, in the database in memory.
    def table(name, &columns)
      raise "#{@name} makes a table and did not ask for a database in memory" unless @database
      unless ActiveRecord::Base.connection_db_config.database == ":memory:"
        raise "#{@name} needs a database in memory, and the application gave #{ActiveRecord::Base.connection_db_config.database}"
      end
      ActiveRecord::Schema.verbose = false
      ActiveRecord::Schema.define { create_table(name, &columns) }
    end

    # Runs each case of the model. The block gets the key and the input named
    # for it, and gives what the gems did, in the model's words: one answer,
    # or a list when one case stands for several values. `on` says what the
    # cases ran on, for a conformance that runs them more than once.
    def cases(inputs, on: nil)
      seen = lines.map do |line|
        key = inputs.keys.select { line == _1 || line.start_with?("#{_1} ") }.max_by(&:size)
        raise "#{@name} has no input for the case #{line.inspect}" unless key
        expected = line.delete_prefix(key).strip
        Array(yield(key, inputs.fetch(key))).each do |actual|
          raise "#{[on, key].compact.join(" ")}: #{actual}, and the model says #{expected}" unless actual == expected
          @count += 1
        end
        key
      end
      missing = inputs.keys - seen
      raise "The model printed no case for #{missing.join(", ")}" unless missing.empty?
    end

    # One fact about the gems that the model leans on and prints no case for.
    def holds(fact)
      raise "#{@name}: it does not hold that #{fact}" unless yield
      @count += 1
    end

    private

    def lines
      raise "#{@name} runs cases and got no file of cases" unless @cases
      @lines ||= File.readlines(@cases, chomp: true).map { _1.split.join(" ") }.reject(&:empty?)
    end
  end
end

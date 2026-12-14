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
# The pipeline gives it two files, each when the contract has one:
#
#   --cases FILE  the cases that the model printed. A case is a line: the
#                 words of its key, then the words the model expects. The
#                 conformance names an input for each key, so a case the
#                 conformance does not know and a key the model does not
#                 print both stop the run.
#   --plan FILE   the lock and the files that the contract stands on.
#
# It prints one JSON document with the number of checks.
#
# A conformance can also hand the contract facts about the gems, which the
# contract reads back when it writes (`page.observed`). Such facts must be
# about the files the contract stands on, so that conformance says
# `plan: :required`: its block runs only when each file of the plan is the
# one the bundle loads, and the document then holds the plan's lock and
# sources beside the facts. With other files loaded it prints the reason
# as "unresolved" and runs nothing, and the contract writes nothing.
#
#     Contracts::Conformance.run("stamp_reader", plan: :required) do |check|
#       check.saw(kinds: ParcelPost::Stamp::KINDS)
#     end

require "digest"
require "json"

module Contracts
  class Conformance
    # Runs the block and prints what it saw. It boots the application
    # first, unless `application: false` says the block loads the gems it
    # needs itself. With `database: :memory` the application's database
    # is a new one in memory, the one place a conformance may write rows.
    def self.run(name, application: true, database: nil, plan: nil, arguments: ARGV, &block)
      raise "A conformance's database is :memory or none, not #{database.inspect}" unless [nil, :memory].include?(database)
      raise "A conformance's plan is :required or none, not #{plan.inspect}" unless [nil, :required].include?(plan)
      raise "#{name} asks for a database and boots no application" if database && !application
      files = arguments.each_slice(2).to_h
      raise "usage: #{name}_conformance.rb [--cases FILE] [--plan FILE]" unless arguments.size.even? && (files.keys - %w[--cases --plan]).empty?
      raise "#{name} hands facts to its contract and got no plan" if plan && !files["--plan"]
      bound = plan ? JSON.parse(File.read(files.fetch("--plan"))) : {}
      ENV["DATABASE_URL"] = "sqlite3::memory:" if database
      require File.expand_path("config/environment") if application
      differing = bound["unresolved"] || displaced(bound.fetch("sources", {}))
      return puts JSON.pretty_generate(unresolved: differing) if differing
      check = new(name, files["--cases"], database, !plan.nil?, bound.fetch("sources", {}))
      block.call(check)
      puts JSON.pretty_generate(bound.merge(seen: check.seen, checks: check.count))
    end

    # Why a file of the plan is not the file the bundle loads, or nil.
    def self.displaced(sources)
      sources.each do |path, row|
        gem = Gem.loaded_specs.each_value.find { _1.full_name == row.fetch("gem") }
        return "the bundle holds no #{row.fetch('gem')}" unless gem
        file = File.join(gem.full_gem_path, path)
        return "#{path} of #{gem.full_name} differs from the locked archive" unless
          File.file?(file) && Digest::SHA256.file(file).hexdigest == row.fetch("sha256")
      end
      nil
    end

    attr_reader :count, :seen

    def initialize(name, cases, database, bound, sources = {})
      @name = name
      @sources = sources
      @cases = cases
      @database = database
      @bound = bound
      @count = 0
      @seen = {}
    end

    # The evidence of each file the contract stands on, by path, as the plan
    # holds it: what the block of `stands_on` gave beside the digest, such as
    # the evidence of a file that is in no gem.
    def sources
      raise "#{@name} reads the evidence of its files, so it must run with `plan: :required`" unless @bound
      @sources
    end

    # Facts about the gems for the contract to read back when it writes:
    # plain values that JSON holds.
    def saw(**facts)
      raise "#{@name} hands facts to its contract, so it must run with `plan: :required`" unless @bound
      @seen.merge!(facts)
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
    def cases(table = nil, on: nil, **named)
      # The inputs come as one hash, or written in the call, where Ruby
      # reads `"key" => value` as keywords.
      inputs = table || named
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

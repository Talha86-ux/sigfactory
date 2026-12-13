# frozen_string_literal: true

# Inspect the shop's differing call shapes before any application method body runs.
# Compare keyword tagging with an ordinary positional hash on the same method.
module Forwarding
  def self.tagged?(method, keywords:)
    rest = method.parameters.assoc(:rest).last
    args = Array.new(method.parameters.count { |kind, _| kind == :req })
    token = Object.new
    trace = TracePoint.new(:call) do |event|
      values = event.binding.local_variable_get(rest)
      raise "Unexpected rest arguments" unless values == [{ size: 1 }]

      throw token, Hash.ruby2_keywords_hash?(values.first)
    end
    catch(token) do
      trace.enable(target: method) do
        keywords ? method.call(*args, size: 1) : method.call(*args, { size: 1 })
        raise "Missed entry to #{method.name}"
      end
    end
  end

  def self.check
    stack = ActionDispatch::MiddlewareStack
    methods = {
      ActionMailer::Base => [:process],
      ActionDispatch::Request => [:method],
      stack => %i[insert insert_after insert_before swap unshift use],
      ActiveRecord::Migration => [:method_missing],
      ActiveSupport::Tryable => %i[try try!],
      Concurrent::Async.const_get(:ClassMethods, false) => [:new],
      Rack::BodyProxy => [:method_missing],
      Rack::MockResponse::Cookie => [:method_missing]
    }
    calls = methods.flat_map do |owner, names|
      receiver = owner.is_a?(Class) ? owner.allocate : Object.new.extend(owner)
      names.map { |name| [owner.name, false, name.to_s, owner.instance_method(name).bind(receiver)] }
    end
    %i[at at_with_coercion].each { |name| calls << ["Time", true, name.to_s, Time.method(name)] }
    calls.each do |owner, _, name, method|
      raise "#{owner} #{name}" unless tagged?(method, keywords: true) && !tagged?(method, keywords: false)
    end

    # Exercise one path through the entire forwarding chain.
    middleware = Class.new do
      attr_reader :size
      def initialize(_app, size:) = @size = size
    end
    chain = stack.new
    chain.use(middleware, size: 1)
    raise unless chain.build(Object.new).size == 1

    engine = Rails::Engine.allocate
    raise unless engine.isolated? == Rails::Engine.isolated?
    begin
      engine.isolated?(:extra)
      raise "The delegate accepted an extra argument"
    rescue ArgumentError => error
      raise unless error.message.include?("wrong number of arguments")
    end
    { keyword_tags: calls.map { _1.first(3) }, delegate: ["Rails::Engine", false, "isolated?"] }
  end
end

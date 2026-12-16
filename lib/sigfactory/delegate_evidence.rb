# frozen_string_literal: true
# rbs_inline: enabled

# Observe Active Support while Rails loads the app. Keep the method that
# came from the compiled delegate, so even another def on the same line
# cannot stand in for it. The signature writer checks the body contract
# and the target separately. Never call the delegate or change lookup.
module Sigfactory
  class DelegateEvidence
    LOOKUP = Module.instance_method(:instance_method) #: UnboundMethod
    NAME = Module.instance_method(:name) #: UnboundMethod

    # @rbs @calls: Array[[Module, UnboundMethod, String, String]]
    # @rbs @delegate: UnboundMethod?
    # @rbs @generate: UnboundMethod?
    # @rbs @engine: Module?

    #: () -> void
    def initialize
      @calls = [] #: Array[[Module, UnboundMethod, String, String]]
      @delegate = nil
      @generate = nil
      @engine = nil
    end

    # A missed definition leaves no evidence. A VM without targeted
    # tracing still loads the same classes.
    #: () -> void
    def start
      return unless defined?(RubyVM::InstructionSequence) && defined?(ActiveSupport::Delegation)

      engine = ActiveSupport.const_get(:Delegation).singleton_class
      delegate = LOOKUP.bind_call(Module, :delegate)
      generate = LOOKUP.bind_call(engine, :generate)
      return unless delegate.owner.equal?(Module) && generate.owner.equal?(engine)

      @engine = engine
      @delegate = delegate
      @generate = generate
      thread = Thread.current
      delegates = [] #: Array[untyped]
      builds = [] #: Array[Array[untyped]]
      @outer = TracePoint.new(:call, :return) do |event|
        next unless Thread.current.equal?(thread)

        event.event == :call ? delegates.push(event.self) : delegates.pop
      end
      @compile = TracePoint.new(:script_compiled) do |event|
        next unless Thread.current.equal?(thread) && builds.size == 1 && delegates.size == 1

        units = builds.fetch(0)
        compiled = event.instruction_sequence #: untyped
        compiled.each_child { |unit| units << unit }
      end
      @inner = TracePoint.new(:call, :return) do |event|
        next unless Thread.current.equal?(thread)

        if event.event == :call
          builds << []
        else
          units = builds.pop
          capture(event, delegates.first, units) if units && delegates.size == 1 && builds.empty?
        end
      end
      @outer&.enable(target: delegate)
      @inner&.enable(target: generate)
      @compile&.enable
    rescue NameError, ArgumentError, NotImplementedError
      stop
      @calls.clear
    end

    # @rbs @outer: TracePoint?
    # @rbs @inner: TracePoint?
    # @rbs @compile: TracePoint?

    #: () -> void
    def stop
      @compile&.disable
      @inner&.disable
      @outer&.disable
    end

    # Only plain names and the default public delegation are needed.
    # Reject nested evaluation where more code was compiled than the
    # definitions that generate reports.
    # @rbs event: TracePoint
    # @rbs owner: Module
    # @rbs units: Array[untyped]
    #: (TracePoint, Module, Array[untyped]) -> void
    def capture(event, owner, units)
      names = event.return_value
      return unless names.is_a?(Array) && units.size == names.size

      frame = event.binding or return
      return unless frame.local_variable_get(:owner).equal?(owner)
      return if frame.local_variable_get(:private) || frame.local_variable_get(:allow_nil)

      receiver = frame.local_variable_get(:to)
      methods = frame.local_variable_get(:methods)
      return unless methods.is_a?(Array) && methods.size == names.size
      return unless receiver.is_a?(Symbol) || receiver.instance_of?(String)

      names.each_with_index do |name, index|
        original = methods.fetch(index)
        next unless original.is_a?(Symbol) && name.is_a?(Symbol)

        method = LOOKUP.bind_call(owner, name)
        next unless method.owner.equal?(owner) && units.include?(RubyVM::InstructionSequence.of(method))

        @calls << [owner, method, receiver.to_s, original.to_s]
      end
    rescue NameError
      # A different generator or a hook may have removed a name.
      nil
    end

    # A collection reader must still be the one Rails installed. An
    # override on the model can return an unrelated object.
    # @rbs models: Array[untyped]
    #: (Array[untyped]) -> Hash[String, String]
    def links(models)
      engine = @engine
      return {} unless engine && @delegate == LOOKUP.bind_call(Module, :delegate) && @generate == LOOKUP.bind_call(engine, :generate)

      found = {} #: Hash[String, String]
      @calls.each do |owner, method, to, original|
        next unless models.any? { _1.equal?(owner) } && to.match?(/\A[a-z_]\w*\z/) && original.match?(/\A[a-z_]\w*[!?]?\z/)
        next unless method == LOOKUP.bind_call(owner, method.name)
        next unless LOOKUP.bind_call(owner, to).owner.equal?(owner.instance_variable_get(:@generated_association_methods))

        found["#{NAME.bind_call(owner)}##{method.name}"] = "#{to}##{original}"
      rescue NameError
        next
      end
      found.sort.to_h
    rescue NameError
      {}
    end
  end
end

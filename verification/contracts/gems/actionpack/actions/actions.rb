# frozen_string_literal: true

# The contract of a controller's entry conditions: in a controller whose
# one before_action, with literal only or except selectors, sets one
# instance variable from a finder, each action that the callback reaches
# sees the record. It writes no signature: it puts a note for the checker
# (`# @type ivar`) at the end of each action's def line in a copy of the
# checked file. README.md beside this file says what it stands on.
#
# Boundary: this file reads the application's checked files and the
# models of the report. It loads no gem of the application;
# actions_conformance.rb does.

require_relative "../../../contract"
# The finder of a model that the private method calls.
require_relative "../../../../application/portable_flow"

module Contracts
  class Actions < Contract
    about "In an action that a before_action with literal only or except selectors runs before, the instance variable that its private finder sets holds the model; where the callback does not run, or the finder may give nil, it may be nil."
    # Where the chain annotated the controllers: after the association
    # predicates, before the effects.
    after "predicates"

    stands_on "actionpack", "lib/abstract_controller/callbacks.rb" => [
      "define_callbacks :process_action,",
      "terminator: ->(controller, result_lambda) { result_lambda.call; controller.performed? },",
      "_normalize_callback_option(options, :only, :if)",
      "_normalize_callback_option(options, :except, :unless)",
      "run_callbacks(:process_action) do"
    ]
    at_run_time "the process_action callbacks of the controller",
      guarded: "the contract reads only a controller whose own class body holds the one before_action, with no skip, no inherited filter, and no other write of the variable"
    # It dispatches each case of the model through a controller with the
    # callback.
    observed_by "actions_conformance"
    assumes "fresh Rails dispatch, no direct action calls",
      "no overrides, inherited or dynamic writes or filter changes",
      "standard finder and callback semantics"

    # A controller of the application's own, one class body, under an
    # ApplicationController that comes straight from ActionController::Base.
    def self.write(page)
      files = page.files
      models = page.report.fetch(:models).to_h { [_1[:owner], _1] }
      groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/") })
      base = groups["ApplicationController"]
      facts = []
      if base.one? && base.first.last.superclass&.slice == "ActionController::Base"
        groups.each do |owner, nodes|
          next unless nodes.one?
          path, node = nodes.first
          next unless path.start_with?("app/controllers/") && node.superclass&.slice == "ApplicationController"
          fact = infer(node, models, files.fetch(path).lines) or next
          fact[:entries].each { page.annotate(path, _1[:line], "# @type ivar #{fact[:variable]}: #{_1[:type]}") }
          facts << fact.merge(owner:, path:)
        end
      end
      # The probe of the chain and the certificate read the controllers,
      # an empty list too.
      page.note(controllers: facts)
    end

    # The before_action of a controller's body: the method it names, and
    # `all`, `only`, or `except` with the literal action names.
    def self.policy(call)
      return unless call.name == :before_action && !call.receiver && !call.block
      args = call.arguments&.arguments
      return unless args && (1..2).cover?(args.size) && args.first.is_a?(Prism::SymbolNode)
      name = args.first.unescaped
      return [name, "all", []] if args.one?
      opts = args.last
      return unless opts.is_a?(Prism::KeywordHashNode) && opts.elements.one?
      pair = opts.elements.first
      return unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
      mode = pair.key.unescaped
      return unless %w[only except].include?(mode)
      values = pair.value.is_a?(Prism::ArrayNode) ? pair.value.elements : [pair.value]
      return unless values.all? { _1.is_a?(Prism::SymbolNode) }
      [name, mode, values.map(&:unescaped)]
    end

    # The controller's fact: its before_action, the private finder that
    # sets one instance variable, and each action with the variable's type.
    def self.infer(node, models, lines)
      return unless node.body.is_a?(Prism::StatementsNode)
      calls, defs = node.body.body.partition { _1.is_a?(Prism::CallNode) }
      return unless calls.size == 2 && calls.last.slice == "private"
      return unless defs.all? { _1.is_a?(Prism::DefNode) && !_1.receiver }
      return unless defs.uniq(&:name).size == defs.size
      filter = policy(calls.first) or return
      setter, mode, names = filter
      boundary = calls.last.location.start_offset
      method = defs.find { _1.name.to_s == setter && _1.location.start_offset > boundary }
      return unless method && !method.parameters && method.body.is_a?(Prism::StatementsNode) && method.body.body.one?
      write = method.body.body.first
      return unless write.is_a?(Prism::InstanceVariableWriteNode)
      result = PortableFlow.result(write.value, {}, {}, models) or return
      variable = write.name.to_s
      return unless variable.match?(/\A@[a-z_]\w*\z/)
      conflict = node.breadth_first_search do |n|
        (n.type.to_s.start_with?("instance_variable_") && n.name == write.name &&
          !n.equal?(write) && !n.is_a?(Prism::InstanceVariableReadNode)) ||
          (n.is_a?(Prism::CallNode) && %i[instance_variable_set remove_instance_variable].include?(n.name))
      end
      return if conflict
      entries = defs.filter_map do |action|
        next if action.location.start_offset > boundary || action.parameters
        line = action.location.start_line
        name = action.name.to_s
        next unless lines.fetch(line - 1).strip == "def #{name}"
        runs = mode == "all" || (names.include?(name) == (mode == "only"))
        type = "::#{result[:owner]}#{'?' if !runs || result[:optional]}"
        { name:, line:, runs:, type: }
      end
      { setter:, mode:, names:, variable:, finder: result, assignment: write.location.start_line,
        callback: calls.first.location.start_line, entries: }
    end

    # Each action of a written controller: the variable has the type of
    # its note; one that may be nil is refused as the model alone.
    def self.examples(probe, report)
      report.fetch("controllers").each do |controller|
        controller.fetch("entries").each do |entry|
          type = entry.fetch("type")
          probe.accepts "v", v: type, as: type
          probe.refuses "v", v: type, as: type.delete_suffix("?") if type.end_with?("?")
        end
      end
    end

    # The uses of `examples`, and then each annotated action, in a copy of
    # the checked files with the contract's notes, calls a method that no
    # class has on the variable: the checker must name the note's type in
    # each refusal, so it read the note there. A use of `examples` stands
    # in a class of its own and cannot show that.
    def self.probe(text, report, checked)
      super(text, report) + uses(text, report, checked)
    end

    def self.uses(text, report, checked)
      copies = checked.dup
      expected = []
      report.fetch(:controllers).each do |fact|
        lines = copies.fetch(fact[:path]).lines
        fact[:entries].each do |entry|
          sentinel = "__action_probe_#{expected.size}__"
          lines.fetch(entry[:line] - 1) << "  #{fact[:variable]}.#{sentinel}\n"
          type = entry[:type]
          receiver = type.end_with?("?") ? "(#{type.chop} | nil)" : type
          expected << [fact[:path], "Type `#{receiver}` does not have method `#{sentinel}`"]
        end
        copies[fact[:path]] = lines.join
      end
      return 0 if expected.empty?
      ds = Portable.measure(copies, text)[:diagnostics]
      actual = ds.select { _1[:id] == "Ruby::NoMethod" && _1[:message].include?("__action_probe_") }
      raise "Unexpected action types: #{expected - actual.map { |d| d.values_at(:path, :message) }}" unless
        actual.map { |d| d.values_at(:path, :message) }.sort == expected.sort
      expected.size
    end

    # For each annotated action: the callback applies to it as the report
    # says, and the record is required exactly when the callback runs and
    # the finder raises on a missing record.
    def self.certify(lean, report, _signatures)
      report.fetch("controllers").each do |controller|
        finder = controller.fetch("finder")
        bang = { "find_by!" => true, "find_by" => false }.fetch(finder.fetch("via"))
        mode = controller.fetch("mode")
        filter = case mode
                 when "all" then ".all"
                 when "only", "except" then "(.#{mode} #{lean.words(controller.fetch('names'))})"
                 else raise "No filter of the model: #{mode}"
                 end
        owner = "::#{finder.fetch('owner')}"
        controller.fetch("entries").each do |entry|
          name = lean.word(entry.fetch("name"))
          required = { owner => true, "#{owner}?" => false }.fetch(entry.fetch("type"))
          lean.state "applies #{name} #{filter} = #{entry.fetch('runs')} ∧ (applies #{name} #{filter} && #{bang}) = #{required}",
            by: Lean::DECIDED, about: "#{controller.fetch('owner')}##{entry.fetch('name')}"
        end
      end
    end
  end
end

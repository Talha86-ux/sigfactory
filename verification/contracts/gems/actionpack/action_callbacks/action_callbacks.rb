# frozen_string_literal: true

# Give a controller block the instance Rails runs it on. The page cache
# wrapper gets a note only if its whole body forwards a single condition.
# A proc supplied by a caller can be an action selector instead.

require_relative "../../../contract"

module Contracts
  class ActionCallbacks < Contract
    about "A before action runs on the controller. A page cache wrapper can pass its own condition to the after action."
    after "controller_responses"
    stands_on "actionpack", "lib/abstract_controller/callbacks.rb" => []
    stands_on "activesupport", "lib/active_support/callbacks.rb" => []
    derives "the receiver of a before action from a request on a fresh controller and the condition from the page cache observation"
    observed_by "action_callbacks_conformance", on: :archives
    at_run_time "the callback chain and the page cache switch", free: "they can skip a block but do not change its receiver when it runs"
    assumes "the application keeps the Rails callbacks, Kernel proc and the page cache methods in place"

    BEFORE = "(*untyped, **untyped) ?{ (?) [self: instance] -> untyped } -> untyped"

    # A note on the proc line applies to the enclosing method. Nothing
    # else in that method may read self, even in another argument of super.
    def self.condition(node)
      return unless node.is_a?(Prism::DefNode) && node.receiver.is_a?(Prism::SelfNode) && node.name == :caches_page
      rest = node.parameters&.rest
      return unless rest.is_a?(Prism::RestParameterNode) && rest.name && node.parameters.compact_child_nodes.one?
      return unless node.body.is_a?(Prism::StatementsNode) && node.body.body.one?
      call = node.body.body.first
      return unless call.is_a?(Prism::SuperNode) && !call.block && call.arguments&.arguments&.size == 2
      args, options = call.arguments.arguments
      return unless args.is_a?(Prism::SplatNode) && args.expression.is_a?(Prism::LocalVariableReadNode) && args.expression.name == rest.name
      return unless options.is_a?(Prism::KeywordHashNode) && options.elements.one?
      pair = options.elements.first
      return unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) && pair.key.unescaped == "if"
      value = pair.value
      return unless value.is_a?(Prism::CallNode) && value.name == :proc && !value.receiver && !value.arguments
      return unless value.block.is_a?(Prism::BlockNode) && !value.block.parameters
      return unless call.location.start_line == call.location.end_line

      call.location
    end

    def self.write(page)
      controllers = page.wrote("strong_parameters") or return
      page.observed(before: true)
      cache = page.wrote("page_caching")&.dig(:observations, "condition")
      groups = PortableSchema.model_nodes(page.files, true)
      blocks = []
      wrappers = []
      controllers.fetch(:controllers).each do |row|
        owner = row.fetch(:owner)
        next unless groups[owner].one?
        path, node = groups[owner].first
        next unless node.body.is_a?(Prism::StatementsNode)
        body = node.body.body
        if body.any? { _1.is_a?(Prism::CallNode) && !_1.receiver && _1.name == :before_action && _1.block.is_a?(Prism::BlockNode) } &&
           body.none? { _1.is_a?(Prism::DefNode) && _1.receiver && _1.name == :before_action } &&
           page.written.methods(owner, :before_action, kind: :singleton).empty?
          page.add("class ::#{owner}\n  def self.before_action: #{BEFORE}\nend\n")
          blocks << owner
        end
        next unless cache && row.fetch(:parent) == "ActionController::Base"
        location = body.filter_map { condition(_1) }
        next unless location.one?
        line = location.first.start_line
        next unless page.takes_note?(path, line, after: location.first.end_column)

        page.annotate(path, line, "# @type self: ::#{owner}")
        wrappers << [owner, path, line]
      end
      page.note(blocks:, wrappers:, condition: !!cache)
    end

    def self.examples(probe, report)
      report.fetch("blocks").each do |owner|
        probe.accepts "#{owner}.before_action { params }", as: "untyped"
        probe.refuses "#{owner}.before_action { missing_parcel_label }", as: "untyped", because: "Ruby::NoMethod"
      end
    end

    def self.certify(lean, report, signatures)
      report.fetch("blocks").each do |owner|
        types = signatures.overloads(owner, :before_action, kind: :singleton)
        lean.decide "onInstance", report.fetch("observations").fetch("before"), types == [BEFORE], about: owner
      end
      expected = report.fetch("wrappers").map { |owner, path, line| [path, line, "# @type self: ::#{owner}"] }
      notes = report.fetch("annotations", []).map { _1.values_at("path", "line", "note") }
      lean.decide "onInstance", expected.empty? || report.fetch("condition"), notes == expected, about: "page cache conditions"
    end
  end
end

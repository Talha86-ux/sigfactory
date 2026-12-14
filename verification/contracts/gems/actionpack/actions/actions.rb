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
# The read of a controller and the probe that the chain runs on the notes.
require_relative "../../../../web/portable_actions"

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
          fact = PortableActions.infer(node, models, files.fetch(path).lines) or next
          fact[:entries].each { page.annotate(path, _1[:line], "# @type ivar #{fact[:variable]}: #{_1[:type]}") }
          facts << fact.merge(owner:, path:)
        end
      end
      # The probe of the chain and the certificate read the controllers,
      # an empty list too.
      page.note(controllers: facts)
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
            by: "by decide", about: "#{controller.fetch('owner')}##{entry.fetch('name')}"
        end
      end
    end
  end
end

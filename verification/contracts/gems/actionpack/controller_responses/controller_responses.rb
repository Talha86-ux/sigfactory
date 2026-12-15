# frozen_string_literal: true

# The contract of controller responses: `head` with a status gives true,
# and a private wrapper of a controller whose one statement is `head`, or a
# `respond_to` whose arms each end in `head` or a `redirect_to` of a plain
# path, gives the union of what its arms give. The signatures declare
# `head`, `respond_to`, and the formats the conformance saw registered, and
# each wrapper with its visibility. The `respond_to` call of a wrapper
# gets a note for the checker (`#: (T)`) at the end of its line in a copy
# of the checked file. README.md beside this file says what it stands on.
#
# Boundary: this file reads the application's own files, the reports of
# the parameter, route, and redirect contracts, and what the conformance
# saw, and writes signatures and notes. It loads no gem of the
# application; controller_responses_conformance.rb does.

require_relative "../../../contract"
# The read of the models.
require_relative "../../../../models/portable_schema"

module Contracts
  class ControllerResponses < Contract
    about "A controller's head gives true, and a private wrapper whose respond_to arms each end in head or a redirect to a plain path gives the union of what its arms give."
    after "routed"

    at_run_time "Mime::Type registry", assumed: "The registered formats keep the names that the collector uses to look up each MIME type."
    at_run_time "Mime::ALL", assumed: "Negotiation and the response table use the same wildcard for the fallback block."
    at_run_time "request.formats and request.variant", free: "They choose a response from the declared alternatives. An unknown format can raise."
    at_run_time "Collector @responses and @variant", assumed: "The collector keeps the blocks and variants supplied by the controller for this request."
    at_run_time "response_body, media_type and response_code", free: "They can prevent a second render or change headers. A normal return from head is still true."

    stands_on "actionpack",
      "lib/action_controller/base.rb" => ["include ConditionalGet", "include MimeResponds"],
      "lib/action_controller/metal/conditional_get.rb" => ["include Head"],
      "lib/action_controller/metal/head.rb" => ["def head(status, options = nil)", "raise ::AbstractController::DoubleRenderError if response_body",
        "if options", "location = options.delete(:location)", "content_type = options.delete(:content_type)", "options.each do |key, value|",
        'headers[key.to_s.split(/[-_]/).each { |v| v[0] = v[0].upcase }.join("-")] = value.to_s',
        "self.status = status", 'self.response_body = ""', "true"],
      "lib/action_controller/metal/mime_responds.rb" => [
        ["def respond_to(*mimes)", "def respond_to(*mimes, &block)"], "if format = collector.negotiate_format(request)", "response = collector.response",
        "response.call if response", "raise ActionController::UnknownFormat", "def custom(mime_type, &block)", "@responses[mime_type] ||= if block_given?",
        "VariantCollector.new(@variant)",
        "elsif response.nil? || response.arity == 0 # `format.html` - just a format, call its block"
      ],
      "lib/action_dispatch/http/mime_negotiation.rb" => ["def negotiate_mime(order)", "return priority", "order.include?(Mime::ALL) ? format : nil"],
      "lib/abstract_controller/collector.rb" => ['def #{sym}(...)', 'custom(Mime[:#{sym}], ...)']
    # The Turbo Stream format is a part: without it the wrappers have the
    # HTML arm alone. The conformance registers the type as the engine
    # does and loads no turbo-rails: the gems it runs on hold none.
    stands_on "turbo-rails", { "lib/turbo/engine.rb" => ['Mime::Type.register "text/vnd.turbo-stream.html", :turbo_stream'] }, part: :turbo, loaded: false
    # It calls head and respond_to on a controller of the booted shop, for
    # each format it saw registered.
    observed_by "controller_responses_conformance"
    assumes "standard Rails controller and MIME dispatch", "archived MIME registrations are active",
      "no dynamic overrides of head, redirect_to or respond_to", "only normal return values"

    STATUSES = %w[ok created accepted no_content not_modified].freeze
    # What the conformance must see for the signatures of head and
    # respond_to to hold.
    HEAD = { result: true, status: 204, double_render: true }.freeze
    # head with options: a key other than location and content_type is a
    # header, its words capitalized and joined by "-", and its value as
    # text.
    OPTIONS = { result: true, header: "/records" }.freeze

    def self.write(page)
      seen = page.observed(head: HEAD, options: OPTIONS, no_block: nil, unknown_format: true, duplicate: true)
      # The wrappers are read from the controllers that the parameter
      # contract declared; with none, there is nothing to write.
      parameters = page.wrote("strong_parameters")
      unless parameters
        page.note(wrappers: [])
        return
      end
      formats = seen.fetch("formats").keys
      # A redirect gives an Integer only where the redirect contract wrote,
      # and then to the path helpers that the route contract typed.
      helpers = (page.wrote("routes")&.fetch(:helpers, nil) || []).map { _1.fetch("name") } if page.wrote("redirects")
      inferred = wrappers(page.files, parameters.fetch(:controllers), formats, helpers)
      rbs = +<<~RBS
        module ::ActionController::MimeResponds
          class Collector
        #{formats.map { "    def #{_1}: () ?{ () -> top } -> void" }.join("\n")}
          end
        end
        class ::ActionController::Base
          def head: (::Integer | ::Symbol | nil, ?::Hash[untyped, untyped]) -> true
                  | (::Integer | ::Symbol | nil, **untyped) -> true
          def respond_to: () { (::ActionController::MimeResponds::Collector) -> void } -> top
        end
      RBS
      inferred.group_by { _1.fetch(:owner) }.each do |name, rows|
        rbs << "class ::#{name}\n"
        rows.each do |row|
          visibility = row[:visibility] == "private" ? "private " : ""
          rbs << "  #{visibility}def #{row.fetch(:method)}: () -> (#{row.fetch(:type)})\n"
        end
        rbs << "end\n"
      end
      page.add(rbs)
      inferred.select { _1[:annotation_line] }.each { page.annotate(_1.fetch(:path), _1.fetch(:annotation_line), "#: (#{_1.fetch(:type)})") }
      page.note(controller: true, wrappers: inferred)
    end

    def self.call?(node, name)
      node.is_a?(Prism::CallNode) && !node.receiver && node.name == name && !node.block && !node.safe_navigation?
    end

    def self.single_body(node)
      return unless node&.body.is_a?(Prism::StatementsNode) && node.body.body.one?
      node.body.body.first
    end

    def self.path_helper?(node, helpers)
      return false unless node.is_a?(Prism::CallNode) && helpers.include?(node.name.to_s) && call?(node, node.name)
      (node.arguments&.arguments || []).all? do |arg|
        arg.is_a?(Prism::InstanceVariableReadNode) || arg.is_a?(Prism::LocalVariableReadNode) ||
          arg.is_a?(Prism::StringNode) || arg.is_a?(Prism::IntegerNode)
      end
    end

    def self.leaf(call, helpers)
      return unless call.is_a?(Prism::CallNode) && call.arguments&.arguments&.one?
      arg = call.arguments.arguments.first
      if call?(call, :head) && (arg.is_a?(Prism::IntegerNode) || (arg.is_a?(Prism::SymbolNode) && STATUSES.include?(arg.unescaped)))
        "true"
      elsif helpers && call?(call, :redirect_to) &&
          (arg.is_a?(Prism::StringNode) || path_helper?(arg, helpers))
        "::Integer"
      end
    end

    def self.arms(call, formats, helpers)
      return unless call.is_a?(Prism::CallNode) && call.name == :respond_to && !call.receiver && !call.arguments
      block = call.block
      return unless block.is_a?(Prism::BlockNode) && block.body.is_a?(Prism::StatementsNode) && block.parameters.is_a?(Prism::BlockParametersNode)
      parameters = block.parameters.parameters
      args = parameters&.compact_child_nodes || []
      return unless args.one? && args.first.is_a?(Prism::RequiredParameterNode) && block.parameters.locals.empty?
      variable = args.first.name
      rows = block.body.body.map do |branch|
        return unless branch.is_a?(Prism::CallNode) && !branch.arguments && !branch.safe_navigation? &&
          branch.receiver.is_a?(Prism::LocalVariableReadNode) && branch.receiver.name == variable
        name = branch.name.to_s
        return unless formats.include?(name) && branch.block.is_a?(Prism::BlockNode) && !branch.block.parameters
        kind = leaf(single_body(branch.block), helpers) or return
        { format: name, kind:, line: branch.location.start_line }
      end
      rows unless rows.empty? || rows.uniq { _1.fetch(:format) }.length != rows.length
    end

    def self.wrappers(files, controllers, formats, helpers)
      groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/controllers/") }, true)
      classes = controllers.map { groups.fetch(_1.fetch(:owner)).first }
      methods = classes.flat_map { |_, node| (node.body&.body || []).grep(Prism::DefNode) }
      return [] if methods.any? { %i[head redirect_to respond_to].include?(_1.name) }
      counts = methods.map(&:name).tally
      classes.flat_map do |path, klass|
        visibility = "public"
        (klass.body&.body || []).filter_map do |node|
          if %i[private protected public].any? { call?(node, _1) } && !node.arguments
            visibility = node.name.to_s
          end
          next unless visibility != "protected" && node.is_a?(Prism::DefNode) && !node.receiver && !node.parameters && counts[node.name] == 1
          call = single_body(node)
          branches = arms(call, formats, helpers)
          next if branches && files.fetch(path).lines.fetch(call.location.end_line - 1).strip != "end"
          type = branches ? branches.map { _1.fetch(:kind) }.uniq.join(" | ") : leaf(call, nil)
          next unless type
          { owner: klass.constant_path.slice, method: node.name.to_s, path:, line: node.location.start_line,
            visibility:, type:, arms: branches, annotation_line: (call.location.end_line if branches) }
        end
      end
    end

    # head is true and not an Integer, and a wrapper is true through the
    # note at the end of its respond_to.
    def self.examples(probe, _report)
      probe.inherits "::ActionController::Base"
      probe.accepts "head(:no_content)", as: "true"
      probe.refuses "head(:no_content)", as: "::Integer"
      probe.accepts 'head(:ok, x_location: "/records")', as: "true"
      probe.refuses 'head(:ok, x_location: "/records")', as: "::Integer"
      probe.accepts "respond_to { |reply| reply.html }", as: "top"
      probe.accepts "respond_to { |reply| reply.html { head(:accepted) } } #: true", as: "true"
      probe.refuses "respond_to { |reply| reply.html { head(:accepted) } } #: true", as: "::Integer"
    end

    # The kinds of the model, by the type a signature writes.
    RETURN_KINDS = { "::Integer" => "ReturnKind.integer", "true" => "ReturnKind.affirmative" }.freeze
    # The arm of each format that the conformance runs: a redirect for HTML
    # and head for Turbo Stream.
    MODELED = { "html" => "ReturnKind.integer", "turbo_stream" => "ReturnKind.affirmative" }.freeze

    # For each format the conformance saw, the kind its arm gave is the
    # kind the model chooses for that format; head gives what the written
    # head declares; and each wrapper's written union covers its arms.
    def self.certify(lean, report, signatures)
      seen = report.fetch("observations")
      model = lean.list(MODELED.map { |format, kind| lean.tuple(lean.word(format), kind) })
      seen.fetch("formats").each do |format, row|
        kind = { Integer => "ReturnKind.integer", TrueClass => "ReturnKind.affirmative" }.fetch(row.fetch("result").class)
        lean.state "choose #{lean.word(row.fetch('selected'))} #{model} = some #{kind}", by: Lean::DECIDED,
          about: "The #{format} arm that the conformance ran gives the kind the model chooses."
      end
      if report["controller"]
        observed = { true => "ReturnKind.affirmative" }.fetch(seen.fetch("head").fetch("result"))
        head, = signatures.methods("ActionController::Base", :head)
        written = head.overloads.map { RETURN_KINDS.fetch(_1.method_type.type.return_type.to_s) }.uniq
        lean.state "#{lean.list([observed])} = #{lean.list(written)}", by: "rfl",
          about: "Each overload of the written head gives what the conformance saw head give."
      end
      report.fetch("wrappers").each do |row|
        definition, = signatures.methods(row.fetch("owner"), row.fetch("method"), kind: :instance)
        type = definition.overloads.first.method_type.type.return_type
        written = lean.list((type.is_a?(RBS::Types::Union) ? type.types : [type]).map { RETURN_KINDS.fetch(_1.to_s) })
        about = "#{row.fetch('owner')}##{row.fetch('method')}"
        lean.state "#{lean.word(row.fetch('visibility'))} = #{lean.word((definition.visibility || :public).to_s)}", by: Lean::DECIDED, about:
        if row["arms"]
          arms = lean.list(row.fetch("arms").map { lean.tuple(lean.word(_1.fetch("format")), RETURN_KINDS.fetch(_1.fetch("kind"))) })
          lean.decide "covers", arms, written, about:
        else
          lean.state "#{written} = [ReturnKind.affirmative]", by: "rfl", about:
        end
      end
    end
  end
end

# frozen_string_literal: true

# The contract of strong parameters: a controller's params reader, a raw
# read with [], and expect with one symbol or a hash of field lists.
# Only the symbol gives a known scalar. README.md beside this file says what it stands on.
#
# Boundary: this file reads the locked source and writes signatures. It
# loads no gem of the application; strong_parameters_conformance.rb does.

require_relative "../../../contract"
require "readers/controllers"

module Contracts
  class StrongParameters < Contract
    about "A controller reads params, a raw value with [], and a scalar or selected fields with expect."
    # The route and cookie stages after it ask whether the controllers stand.
    after "numeric_parsers"

    SCALARS = %w[String Symbol NilClass Numeric TrueClass FalseClass Date Time StringIO IO ActionDispatch::Http::UploadedFile Rack::Test::UploadedFile].freeze

    stands_on "actionpack", "lib/action_controller/base.rb" => ["include StrongParameters"],
      "lib/action_dispatch/http/upload.rb" => ["class UploadedFile"]
    # The evidence keeps the table as this read of the source gives it: the
    # certificate hands it to Lean beside the alias decoded from the written
    # RBS, so the two sides of that check do not come from one constant.
    # The contract stops when the locked source lists other scalar classes.
    stands_on "actionpack", "lib/action_controller/metal/strong_parameters.rb" => [
      "def params", "Parameters.new(request.parameters, context)", "def [](key)",
      "convert_hashes_to_parameters(key, @parameters[key])", "def expect(*filters)",
      "params = permit_filters(filters)", "values = params.require(keys)", "values.size == 1 ? values.first : values",
      "if value.present? || value == false", "PERMITTED_SCALAR_TYPES.any? { |type| value.is_a?(type) }",
      "when Symbol, String",
      # Rails 8.2 passes the multi-parameter keys too; the scalar check on
      # the permitted key is the same.
      ["permitted_scalar_filter(params, filter)", "permitted_scalar_filter(params, filter, multi_parameter_keys)"]
    ] do |source|
      scalars = table(source)
      { table: scalars } if scalars == SCALARS
    end
    stands_on "activesupport", "lib/active_support/core_ext/object/blank.rb" => ["def presence", "self if present?"]
    # The type of a controller's params, which the gem ships too: the
    # pipeline writes and probes this text, and the gem gives it to every app
    # whose Action Pack holds a reviewed body of the reader.
    PARAMS = "() -> ::ActionController::Parameters"
    gives "ActionController::StrongParameters#params", PARAMS,
      by: ["ActionController::StrongParameters#params"]
    stands_on "rack-test", "lib/rack/test/uploaded_file.rb" => ["class UploadedFile"]
    # permit builds a new Parameters of its own class and returns it once
    # permit! has marked it, whatever the request holds. The call shapes of
    # Sigfactory::CallShapes end in this result: require(:key).permit, since
    # only Parameters among the values a parameter can be answers permit,
    # and expect(key: [:a]), since permit_hash keeps the key only when its
    # value is Parameters and expect returns the one value it required.
    stands_on "actionpack", "lib/action_controller/metal/strong_parameters.rb" => [
      "ActionController::Parameters#permit: permit_filters(filters, on_unpermitted: self.class.action_on_unpermitted_parameters, explicit_arrays: false)",
      "ActionController::Parameters#permit_filters: params = self.class.new",
      "ActionController::Parameters#permit_filters: params.permit!",
      "ActionController::Parameters#permit!: @permitted = true",
      "ActionController::Parameters#require: value = self[key]",
      "ActionController::Parameters#hash_filter: params[key] = result unless result.nil?",
      "ActionController::Parameters#permit_value: elsif explicit_arrays # Declaration { user: { address: ... } } or { user: [:name, ...] } (only allows hash value)",
      "ActionController::Parameters#permit_hash: return unless value.is_a?(Parameters)"
    ]
    # merge and reverse_merge build a new Parameters of their own class from
    # the merged hash, as permit does, so a shape may end in either.
    stands_on "actionpack", "lib/action_controller/metal/strong_parameters.rb" => [
      "ActionController::Parameters#merge: @parameters.merge(other_hash.to_h)",
      "ActionController::Parameters#reverse_merge: other_hash.to_h.merge(@parameters)",
      "ActionController::Parameters#new_instance_with_inherited_permitted_status: self.class.new(hash, @logging_context).tap do |new_instance|"
    ]
    MERGE = "(untyped) -> ::ActionController::Parameters"
    gives "ActionController::Parameters#merge", MERGE,
      by: %w[merge new_instance_with_inherited_permitted_status].map { "ActionController::Parameters##{_1}" }
    gives "ActionController::Parameters#reverse_merge", MERGE,
      by: %w[reverse_merge new_instance_with_inherited_permitted_status].map { "ActionController::Parameters##{_1}" }
    PERMIT = "(*untyped) -> ::ActionController::Parameters"
    # The type itself reads permit, permit_filters, and permit!. The call
    # shapes stand on this member, so it also names the methods they read:
    # a change in one of them takes the type away, which is never wrong.
    gives "ActionController::Parameters#permit", PERMIT,
      by: %w[permit permit_filters permit! require expect hash_filter permit_value permit_hash].map { "ActionController::Parameters##{_1}" }
    at_run_time "ActionController::Parameters::PERMITTED_SCALAR_TYPES",
      guarded: "the classes in SCALARS; the contract stops when the locked source lists other classes. The list is read from the source, not from the running app. The Lean checker of the alias takes the list as an argument, as the source gives it"
    # It reads each Lean case through Parameters and a controller.
    observed_by "strong_parameters_conformance"
    assumes "request values are standard parsed HTTP parameters or permitted scalar objects",
      "no custom parameter parser, forced parameter replacement, or overriding dispatch"

    # The scalar classes as the locked source lists them, or nil when the
    # table is not written as one constant a line.
    def self.table(source)
      listed = source[/PERMITTED_SCALAR_TYPES = \[\n(.*?)^\s*\]/m, 1]
      listed&.lines&.filter_map { _1.strip[/\A([A-Z]\w*(?:::[A-Z]\w*)*),\z/, 1] }
    end

    PARAMETERS = "::ActionController::Parameters"

    def self.examples(probe, _report)
      probe.accepts "p.expect(:value)", p: PARAMETERS, as: "::ActionController::scalar_parameter"
      probe.accepts "p.expect(order: [:note, :status])", p: PARAMETERS, as: "untyped"
      probe.accepts "p[:value]", p: PARAMETERS, as: "::ActionController::parameter_value"
      probe.accepts "v.presence", v: "::String", as: "::String?"
      probe.accepts "p.permit(:note, :status)", p: PARAMETERS, as: PARAMETERS
      probe.accepts "p.merge(note: 1)", p: PARAMETERS, as: PARAMETERS
      probe.refuses "p.expect(:value)", p: PARAMETERS, as: "::String"
      probe.refuses "p[:value]", p: PARAMETERS, as: "::ActionController::scalar_parameter"
      probe.refuses "v.presence", v: "::String", as: "::String"
      probe.refuses "p.permit(:note)", p: PARAMETERS, as: "::String"
    end

    def self.write(page)
      files = page.files
      text = page.text
      rows = Controllers.of(files)
      page.note(controllers: rows)
      return if rows.empty?
      page.sources
      scalar = (SCALARS - %w[NilClass TrueClass FalseClass]).map { "::#{_1}" }.join(" | ") + " | bool"
      signatures = <<~RBS
        class ::Date
        end
        module ::ActionDispatch
        end
        module ::ActionDispatch::Http
        end
        class ::ActionDispatch::Http::UploadedFile
        end
        module ::Rack
        end
        module ::Rack::Test
        end
        class ::Rack::Test::UploadedFile
        end
        class ::Object
          def presence: () -> self?
        end
        module ::ActionController
          type scalar_parameter = #{scalar}
          type parameter_value = scalar_parameter | ::ActionController::Parameters | ::Array[::Object] | nil
        end
        class ::ActionController::Parameters
          def []: (::String | ::Symbol) -> ::ActionController::parameter_value
          def expect: (::Symbol) -> ::ActionController::scalar_parameter
                      | (::Hash[::Symbol, ::Array[::Symbol]]) -> untyped
          def permit: #{PERMIT}
          def merge: #{MERGE}
          def reverse_merge: #{MERGE}
        end
        class ::ActionController::Base
          def params: #{PARAMS}
        end
      RBS
      # An API controller reads params from the same StrongParameters module.
      if rows.any? { _1[:parent] == "ActionController::API" }
        signatures << "class ::ActionController::API\n  def params: #{PARAMS}\nend\n"
      end
      # A namespaced controller's outer names are modules: Zeitwerk makes a
      # directory with no file of its own one. One an app file writes as a
      # class, or that nothing declares yet as a module, keeps the controller
      # out.
      kinds = files.each_value.flat_map { |source| Sigfactory::Outline.of(source).map { [_1.name, _1.kind] } }
      declared = (text + signatures).scan(/^\s*(class|module) ::([A-Z]\w*(?:::[A-Z]\w*)*)/).to_h { [_2, _1] }
      modules = []
      rows = rows.select do |row|
        outer = row[:owner].split("::")[0...-1]
        names = (1..outer.size).map { outer.first(_1).join("::") }
        next false unless names.all? { |outer_name| declared[outer_name] == "module" || (!declared.key?(outer_name) && kinds.none? { |name, kind| name == outer_name && kind == "class" }) }
        modules.concat(names.reject { declared.key?(_1) })
        true
      end
      rows = rows.select { |row| row[:parent].start_with?("ActionController::") || rows.any? { _1[:owner] == row[:parent] } } until
        rows.all? { |row| row[:parent].start_with?("ActionController::") || rows.any? { _1[:owner] == row[:parent] } }
      modules.uniq.each { signatures << "module ::#{_1}\nend\n" }
      rows.each { |row| signatures << "class ::#{row[:owner]} < ::#{row[:parent]}\nend\n" }
      page.add(signatures)
      page.note(controllers: rows, scalars: SCALARS)
    end

    # Lean decides whether the alias as written is the table's: the table
    # comes from the read of the locked source, and the alias from the RBS.
    def self.certify(lean, report, signatures)
      aliases = signatures.aliases("ActionController")
      # The shape around the alias, which no theorem speaks of: where the
      # alias is used. A change here is a change of the contract, not of an app.
      raise "Raw alternatives changed" unless aliases.fetch("parameter_value").sort ==
        ["scalar_parameter", "::ActionController::Parameters", "::Array[::Object]", "nil"].sort
      expect = signatures.overloads("ActionController::Parameters", :expect)
      raise "Expect signature changed" unless expect == ["(::Symbol) -> ::ActionController::scalar_parameter",
        "(::Hash[::Symbol, ::Array[::Symbol]]) -> untyped"]
      table = report.fetch("sources").each_value.filter_map { _1["table"] }
      raise "The report holds #{table.size} tables of scalar classes" unless table.one?
      lean.decide "accepts", lean.words(table.first), lean.words(aliases.fetch("scalar_parameter"))
    end
  end
end

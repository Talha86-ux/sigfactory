# frozen_string_literal: true

# The contract of strong parameters: a controller's params reader, a raw
# read with [], and expect with one symbol, which gives a permitted scalar
# and never nil. README.md beside this file says what it stands on.
#
# Boundary: this file reads the locked source and writes signatures. It
# loads no gem of the application; strong_parameters_conformance.rb does.

require_relative "../../../../web/portable_parameters"

module Contracts
  module StrongParameters
    # The stage whose signatures this contract reads. The route and cookie
    # stages after it ask whether the controllers stand.
    AFTER = "formatted"
    # strong_parameters_conformance reads each Lean case through Parameters and a controller.
    OBSERVED_BY = %w[strong_parameters_conformance].freeze
    RUN_TIME_VALUES = {
      "ActionController::Parameters::PERMITTED_SCALAR_TYPES" =>
        "guarded: the classes in SCALARS; the contract stops when the locked source lists other classes. The list is read from the source, not from the running app. The Lean checker of the alias takes the list as an argument, as the source gives it"
    }.freeze
    SCALARS = %w[String Symbol NilClass Numeric TrueClass FalseClass Date Time StringIO IO ActionDispatch::Http::UploadedFile Rack::Test::UploadedFile].freeze
    FILES = {
      "actionpack" => {
        "lib/action_controller/base.rb" => ["include StrongParameters"],
        "lib/action_controller/metal/strong_parameters.rb" => [
          "def params", "Parameters.new(request.parameters, context)", "def [](key)",
          "convert_hashes_to_parameters(key, @parameters[key])", "def expect(*filters)",
          "params = permit_filters(filters)", "values = params.require(keys)", "values.size == 1 ? values.first : values",
          "if value.present? || value == false", "PERMITTED_SCALAR_TYPES.any? { |type| value.is_a?(type) }",
          "when Symbol, String",
          # Rails 8.2 passes the multi-parameter keys too; the scalar check on
          # the permitted key is the same.
          ["permitted_scalar_filter(params, filter)", "permitted_scalar_filter(params, filter, multi_parameter_keys)"]
        ],
        "lib/action_dispatch/http/upload.rb" => ["class UploadedFile"]
      },
      "activesupport" => { "lib/active_support/core_ext/object/blank.rb" => ["def presence", "self if present?"] },
      "rack-test" => { "lib/rack/test/uploaded_file.rb" => ["class UploadedFile"] }
    }.freeze

    # The scalar classes as the locked source lists them, or nil when the
    # table is not written as one constant a line.
    def self.table(source)
      listed = source[/PERMITTED_SCALAR_TYPES = \[\n(.*?)^\s*\]/m, 1]
      listed&.lines&.filter_map { _1.strip[/\A([A-Z]\w*(?:::[A-Z]\w*)*),\z/, 1] }
    end

    # The evidence of each file in FILES, or nil when one does not stand.
    # The contract stops when the locked source lists other scalar classes.
    # The evidence keeps the table as this read of the source gives it: the
    # certificate hands it to Lean beside the alias decoded from the written
    # RBS, so the two sides of that check do not come from one constant.
    def self.sources(lock, cache)
      PortableParameters.sources(lock, cache, files: FILES) do |path, source|
        next {} unless path.end_with?("/strong_parameters.rb")
        scalars = table(source)
        { table: scalars } if scalars == SCALARS
      end
    end

    def self.probe(signature, report)
      return 0 unless report[:sources]
      ruby = <<~RUBY
        class ParameterProbe
          def scalar(p) = p.expect(:value)
          def raw(p) = p[:value]
          def maybe(v) = v.presence
          def wrong_scalar(p) = p.expect(:value)
          def wrong_raw(p) = p[:value]
          def wrong_presence(v) = v.presence
        end
      RUBY
      rbs = <<~RBS
        class ParameterProbe
          def scalar: (::ActionController::Parameters) -> ::ActionController::scalar_parameter
          def raw: (::ActionController::Parameters) -> ::ActionController::parameter_value
          def maybe: (::String) -> ::String?
          def wrong_scalar: (::ActionController::Parameters) -> ::String
          def wrong_raw: (::ActionController::Parameters) -> ::ActionController::scalar_parameter
          def wrong_presence: (::String) -> ::String
        end
      RBS
      errors = Portable.measure({ "app/parameter_probe.rb" => ruby }, signature + rbs)[:diagnostics]
      expected = [5, 6, 7].map { [_1, "Ruby::MethodBodyTypeMismatch"] }
      raise "Unexpected parameter diagnostics #{errors}" unless errors.map { _1.values_at(:line, :id) }.sort == expected
      expected.size
    end

    def self.render(run)
      files = run.files
      text = run.text
      rows = PortableParameters.controllers(files)
      return [text, { controllers: [] }] if rows.empty?
      sources = sources(run.lock, run.cache)
      return [text, { controllers: rows, unresolved: "missing matching Rails source" }] unless sources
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
        end
        class ::ActionController::Base
          def params: () -> ::ActionController::Parameters
        end
      RBS
      # An API controller reads params from the same StrongParameters module.
      if rows.any? { _1[:parent] == "ActionController::API" }
        signatures << "class ::ActionController::API\n  def params: () -> ::ActionController::Parameters\nend\n"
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
      [text + signatures, { controllers: rows, sources:, scalars: SCALARS,
         assumptions: ["request values are standard parsed HTTP parameters or permitted scalar objects",
           "no custom parameter parser, forced parameter replacement, or overriding dispatch"] }]
    end
  end
end

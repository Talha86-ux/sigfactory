# frozen_string_literal: true

require_relative "portable_actions"

module PortableParameters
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

  def self.sources(lock, cache, files: FILES)
    packages = Inventory.packages(lock, cache)
    evidence = {}
    files.each do |name, paths|
      gem = packages.find { _1[:name] == name }
      return unless gem && gem[:sha256]
      Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |path, entry|
        markers = paths[path] or next
        source = entry.read
        evidence[path] = source_evidence(path, source, markers, gem[:id])
      end
      return unless paths.keys.all? { evidence[_1] }
    end
    evidence
  end

  def self.source_evidence(path, source, markers, gem)
    lines = source.lines.map(&:strip)
    # A marker is one line, or the lines one Rails version or another writes.
    found = markers.map { |marker| Array(marker).filter_map { lines.index(_1) }.first }
    return if found.include?(nil)
    if path.end_with?("/strong_parameters.rb")
      table = source[/PERMITTED_SCALAR_TYPES = \[\n(.*?)^\s*\]/m, 1]
      scalars = table&.lines&.filter_map { _1.strip[/\A([A-Z]\w*(?:::[A-Z]\w*)*),\z/, 1] }
      return unless scalars == SCALARS
    end
    { gem:, sha256: Digest::SHA256.hexdigest(source), lines: found.map(&:succ) }
  end

  def self.controllers(files)
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/controllers/") })
    rows = {}
    loop do
      base = rows.size
      groups.each do |name, entries|
        next unless entries.one? && !rows.key?(name)
        path, node = entries.first
        parent = node.superclass&.slice&.delete_prefix("::")
        next unless parent == "ActionController::Base" || rows.key?(parent)
        rows[name] = { owner: name, parent:, path:, line: node.location.start_line }
      end
      break if rows.size == base
    end
    rows.values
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

  def self.render(files, lock, cache, text)
    rows = controllers(files)
    return [text, { controllers: [] }] if rows.empty?
    sources = sources(lock, cache)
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
    rows.each { |row| signatures << "class ::#{row[:owner]} < ::#{row[:parent]}\nend\n" }
    [text + signatures, { controllers: rows, sources:, scalars: SCALARS,
       assumptions: ["request values are standard parsed HTTP parameters or permitted scalar objects",
         "no custom parameter parser, forced parameter replacement, or overriding dispatch"] }]
  end
end

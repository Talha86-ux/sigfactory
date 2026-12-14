# frozen_string_literal: true

# Verify normal GlobalID returns and the Rails identification mixin.
require_relative "../web/portable_parameters"

module PortableGlobalID
  # The conformance makes and parses global ids in a child process.
  OBSERVED_BY = %w[global_id_conformance].freeze

  ID = "lib/global_id/identification.rb"
  VALUE = "lib/global_id/global_id.rb"
  URI = "lib/global_id/uri/gid.rb"
  RAILTIE = "lib/global_id/railtie.rb"
  ENCODER = "lib/base64.rb"
  URI_PARSER = "lib/uri/common.rb"
  MARKERS = {
    "globalid" => {
      VALUE => ["def parse(gid, options = {})", "gid.is_a?(self) ? gid : new(gid, options)",
        "new(Base64.urlsafe_decode64(gid), options) rescue nil", "Base64.urlsafe_encode64(to_s, padding: false)",
        "delegate :app, :model_name, :model_id, :params, :to_s, :deconstruct_keys, to: :uri"],
      URI => ["class MissingModelIdError < URI::InvalidComponentError; end",
        "@model_id = model_id_parts.length == 1 ? model_id_parts.first : model_id_parts"],
      RAILTIE => ["ActiveSupport.on_load(:active_record) do", "send :include, GlobalID::Identification"]
    },
    "base64" => { ENCODER => ["def urlsafe_encode64(bin, padding: true)", 'str.tr!("+/", "-_")'] },
    "uri" => { URI_PARSER => ["module URI"] }
  }.freeze
  IDENTIFICATION = [
    ["def to_gid_param(...)", "GlobalID.create(self, global_id_options(options))", "to_global_id(...).to_param"],
    ["def to_gid_param(options = {})", "GlobalID.create(self, options)", "to_global_id(options).to_param"]
  ].freeze
  CHECKS = %w[mixin alias_match missing_id missing_app bad_encoding bad_uri accepts_gid argument_app scalar composite].freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    identification = IDENTIFICATION.lazy.map do |markers|
      PortableParameters.sources(lock, cache, files: { "globalid" => { ID => markers } })
    end.find(&:itself)
    return { unresolved: "missing matching GlobalID sources" } unless sources && identification
    { lock: Digest::SHA256.hexdigest(lock), sources: sources.merge(identification) }
  end

  def self.render(signature, path, lock, cache)
    return [signature, { unresolved: "no GlobalID conformance" }] unless File.file?(path)
    conformance = JSON.parse(File.binread(path))
    return [signature, conformance.transform_keys(&:to_sym)] if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different GlobalID sources" unless conformance.slice("lock", "sources") == expected
    raise "Different GlobalID observations" unless conformance.fetch("checks") == CHECKS.to_h { [_1, true] } &&
      conformance.fetch("samples").size == 3
    extension = <<~RBS
      class ::GlobalID
        def self.parse: (::String | ::GlobalID) -> ::GlobalID?
        def app: () -> ::String
        def model_name: () -> ::String
        def model_id: () -> (::String | ::Array[::String])
        def to_s: () -> ::String
        def to_param: () -> ::String
      end
      module ::GlobalID::Identification
        def to_global_id: (?{ ?app: ::String }) -> ::GlobalID
        def to_gid: (?{ ?app: ::String }) -> ::GlobalID
        def to_gid_param: (?{ ?app: ::String }) -> ::String
      end
      class ::ActiveRecord::Base
        include ::GlobalID::Identification
      end
    RBS
    [signature + extension, { observations: conformance, probes: probe(extension),
      certificate: certificate(extension, conformance) }]
  end

  def self.probe(extension)
    ruby = <<~RUBY
      class GlobalIDProbe < ActiveRecord::Base
        def token = to_gid_param
        def alternate = to_gid_param(app: "alternative")
        def record_id = GlobalID.parse(token)&.model_id
        def bad_option = to_gid_param(app: 1)
        def assumed_exists = GlobalID.parse("not a gid")
        def assumed_string = to_gid.model_id
      end
    RUBY
    rbs = <<~RBS
      module ::ActiveRecord
      end
      class GlobalIDProbe < ::ActiveRecord::Base
        def token: () -> ::String
        def alternate: () -> ::String
        def record_id: () -> (::String | ::Array[::String] | nil)
        def bad_option: () -> void
        def assumed_exists: () -> ::GlobalID
        def assumed_string: () -> ::String
      end
    RBS
    diagnostics = Portable.measure({ "app/global_id_probe.rb" => ruby }, rbs + extension).fetch(:diagnostics)
    expected = [[5, "Ruby::ArgumentTypeMismatch"], [6, "Ruby::MethodBodyTypeMismatch"], [7, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected GlobalID diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 3, rejected: expected.size }
  end

  def self.certificate(extension, conformance)
    declarations = RBS::Parser.parse_signature(extension).last
    shapes = declarations.first.members.to_h { [_1.name, _1.overloads.first.method_type.type.return_type.to_s] }
    verified = shapes.values_at(:parse, :model_id, :to_param) == ["::GlobalID?", "::String | ::Array[::String]", "::String"]
    samples = conformance.fetch("samples").map do |uri, token|
      raise "Unexpected GlobalID encoding evidence" unless uri.match?(%r{\Agid://[A-Za-z0-9_:/%+-]+\z}) &&
        token.match?(/\A[A-Za-z0-9_-]+\z/)
      "example : parameter #{uri.dump} = #{token.dump}.toList := by decide"
    end
    (["import GlobalIDEncoding", "open Sigfactory.GlobalIDEncoding"] + samples +
      ["example : #{verified} = true := by decide"]).join("\n") + "\n"
  end
end

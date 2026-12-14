# frozen_string_literal: true

# The contract of GlobalID for records: what `GlobalID.parse` and the
# readers of a global id give, and the three methods that
# `GlobalID::Identification` adds to every Active Record model. README.md
# beside this file says what it stands on.
#
# Boundary: this file reads the locked source and what the conformance
# saw, and writes signatures. It loads no gem of the application;
# global_id_conformance.rb does, in a child Ruby.

require_relative "../../../contract"

module Contracts
  class GlobalId < Contract
    about "GlobalID for records: GlobalID.parse, the readers of a global id, and to_global_id, to_gid, and to_gid_param on a model."
    # Among the stages that type calls into the gems, where the chain declared it.
    after "transaction"

    stands_on "globalid",
      "lib/global_id/global_id.rb" => ["def parse(gid, options = {})", "gid.is_a?(self) ? gid : new(gid, options)",
        "new(Base64.urlsafe_decode64(gid), options) rescue nil", "Base64.urlsafe_encode64(to_s, padding: false)",
        "delegate :app, :model_name, :model_id, :params, :to_s, :deconstruct_keys, to: :uri"],
      "lib/global_id/uri/gid.rb" => ["class MissingModelIdError < URI::InvalidComponentError; end",
        "@model_id = model_id_parts.length == 1 ? model_id_parts.first : model_id_parts"],
      "lib/global_id/railtie.rb" => ["ActiveSupport.on_load(:active_record) do", "send :include, GlobalID::Identification"],
      # One release forwards its arguments, another names them.
      "lib/global_id/identification.rb" => [["def to_gid_param(...)", "def to_gid_param(options = {})"],
        ["GlobalID.create(self, global_id_options(options))", "GlobalID.create(self, options)"],
        ["to_global_id(...).to_param", "to_global_id(options).to_param"]]
    stands_on "base64", "lib/base64.rb" => ["def urlsafe_encode64(bin, padding: true)", 'str.tr!("+/", "-_")']
    stands_on "uri", "lib/uri/common.rb" => ["module URI"]
    at_run_time "GlobalID.app", free: "create raises with no app, and app= keeps a text that is a host name alone, so app is a String with every value"
    # It makes and parses global ids of two models in a made-up Rails application.
    observed_by "global_id_conformance", on: :archives
    assumes "the application loads GlobalID's railtie, as Rails does", "no file of the application defines these methods again"

    # What each typed method gave in the conformance, in the kinds of the
    # Lean model. The signatures below say the same, and Lean compares
    # the two for each run.
    GIVES = {
      "GlobalID.parse" => %w[gid none], "GlobalID#app" => %w[text], "GlobalID#model_name" => %w[text],
      "GlobalID#model_id" => %w[text texts], "GlobalID#to_s" => %w[text], "GlobalID#to_param" => %w[text],
      "GlobalID::Identification#to_global_id" => %w[gid], "GlobalID::Identification#to_gid" => %w[gid],
      "GlobalID::Identification#to_gid_param" => %w[text]
    }.freeze
    # The kind of each type that the signatures give back.
    KINDS = { "::GlobalID" => "gid", "::String" => "text", "::Array[::String]" => "texts" }.freeze

    def self.write(page)
      seen = page.observed
      raise "Different GlobalID observations" unless seen.fetch("kinds") == GIVES && seen.fetch("samples").size == 3
      page.add(<<~RBS)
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
      page.note(kinds: seen.fetch("kinds"), samples: seen.fetch("samples"))
    end

    def self.examples(probe, _report)
      probe.inherits "::ActiveRecord::Base"
      probe.accepts "to_gid_param", as: "::String"
      probe.accepts 'to_gid_param(app: "alternative")', as: "::String"
      probe.accepts "GlobalID.parse(to_gid_param)&.model_id", as: "::String | ::Array[::String] | nil"
      probe.refuses "to_gid_param(app: 1)", because: "Ruby::ArgumentTypeMismatch"
      probe.refuses 'GlobalID.parse("not a gid")', as: "::GlobalID"
      probe.refuses "to_gid.model_id", as: "::String"
    end

    def self.certify(lean, report, signatures)
      report.fetch("samples").each do |uri, token|
        lean.decide "checkParameter", lean.word(uri), lean.word(token),
          about: "The parameter that GlobalID made of this URI is the encoding of the model."
      end
      report.fetch("kinds").each do |method, seen|
        owner, name = method.split(/[.#]/)
        written = signatures.methods(owner, name.to_sym).flat_map(&:overloads).flat_map { kinds(_1.method_type.type.return_type) }
        lean.decide "checkKinds", lean.tags(written.uniq), lean.tags(seen),
          about: "What #{method} gives back as written, and what the conformance saw it give."
      end
    end

    # The kinds that one written type takes.
    def self.kinds(type)
      case type
      when RBS::Types::Optional then kinds(type.type) + ["none"]
      when RBS::Types::Union then type.types.flat_map { kinds(_1) }
      else [KINDS.fetch(type.to_s)]
      end
    end
  end
end

# frozen_string_literal: true

# The contract of the readers that has_one_attached and has_many_attached
# make: each gives an ActiveStorage::Attached::One or ::Many, never nil,
# and attached? on that proxy is a bool. README.md beside this file says
# what it stands on.
#
# Boundary: this file reads the models' class bodies and what the
# conformance saw, and writes signatures. It loads no gem;
# attachments_conformance.rb runs the macros on a made-up Rails
# application of the locked archives.

require_relative "../../../contract"
require "readers/schema"
require_relative "../../../../web/portable_application"

module Contracts
  class Attachments < Contract
    about "The reader has_one_attached makes is an ActiveStorage::Attached::One, the reader has_many_attached makes is an ActiveStorage::Attached::Many, neither is nil, and attached? on each is a bool."
    # The model surface may already have declared the readers untyped,
    # from a booted copy. This contract types them after that.
    after "model_surface"

    stands_on "activestorage",
      "lib/active_storage/attached/model.rb" => [
        # Rails 8.2 added analyze: and **options. The reader the contract
        # reads is still the generated method that keeps One or Many.
        [["ActiveStorage::Attached::Model#has_one_attached: def has_one_attached(name, dependent: :purge_later, service: nil, strict_loading: false)"],
         ["ActiveStorage::Attached::Model#has_one_attached: def has_one_attached(name, dependent: :purge_later, service: nil, strict_loading: false, analyze: nil, **options)"]],
        "ActiveStorage::Attached::Model#has_one_attached: @active_storage_attached[:\#{name}] ||= ActiveStorage::Attached::One.new(\"\#{name}\", self)",
        [["ActiveStorage::Attached::Model#has_many_attached: def has_many_attached(name, dependent: :purge_later, service: nil, strict_loading: false)"],
         ["ActiveStorage::Attached::Model#has_many_attached: def has_many_attached(name, dependent: :purge_later, service: nil, strict_loading: false, analyze: nil, **options)"]],
        "ActiveStorage::Attached::Model#has_many_attached: @active_storage_attached[:\#{name}] ||= ActiveStorage::Attached::Many.new(\"\#{name}\", self)"
      ],
      "lib/active_storage/attached/one.rb" => [
        "ActiveStorage::Attached::One#attachment: change.present? ? change.attachment : record.public_send(\"\#{name}_attachment\")",
        "ActiveStorage::Attached::One#attached?: attachment.present?"
      ],
      "lib/active_storage/attached/many.rb" => [
        "ActiveStorage::Attached::Many#attachments: change.present? ? change.attachments : record.public_send(\"\#{name}_attachments\")",
        "ActiveStorage::Attached::Many#attached?: attachments.any?"
      ]
    at_run_time "@active_storage_attached", assumed: "the generated reader keeps the proxy on the record, and no application file writes that hash"
    at_run_time "the attachment associations", assumed: "name_attachment and name_attachments are the associations has_one_attached and has_many_attached declare"
    observed_by "attachments_conformance", on: :archives
    assumes "no file of the application defines the reader again on a model that calls the macro",
      "ActiveStorage::Attached::Model is included in the model's ancestors, as Active Record loads it"

    ONE = "::ActiveStorage::Attached::One"
    MANY = "::ActiveStorage::Attached::Many"
    ATTACHED = "() -> bool"
    SEEN = {
      one_is_one: true, many_is_many: true, one_missing: false, many_missing: false,
      empty_one: false, empty_many: false, filled_one: true, filled_many: true
    }.freeze
    RETURNS = { "one" => ONE, "many" => MANY }.freeze
    MACROS = { has_one_attached: "one", has_many_attached: "many" }.freeze

    def self.write(page)
      page.observed(**SEEN)
      seen = page.observed
      methods = {
        "one" => Array(seen.fetch("one_methods")),
        "many" => Array(seen.fetch("many_methods"))
      }
      page.rewrite { |text| declare(text, methods) }
      rows = typed(page)
      rows.group_by { _1.fetch(:owner) }.each do |owner, list|
        page.rewrite { |text| type_readers(text, owner, list) }
        missing = list.reject { |row| page.written.methods("::#{owner}", row.fetch(:name), kind: :instance).any? }
        next if missing.empty?

        page.add("class ::#{owner}\n#{missing.map { |row| "  def #{row.fetch(:name)}: () -> #{RETURNS.fetch(row.fetch(:kind))}\n" }.join}end\n")
      end
      page.note(rows:, one_methods: methods.fetch("one"), many_methods: methods.fetch("many"))
    end

    def self.examples(probe, report)
      probe.accepts "one.attached?", one: ONE, as: "bool"
      probe.refuses "one.attached?", one: ONE, as: "::String"
      probe.accepts "many.attached?", many: MANY, as: "bool"
      report.fetch("rows").each do |row|
        owner = "::#{row.fetch('owner')}"
        type = RETURNS.fetch(row.fetch("kind"))
        probe.accepts "record.#{row.fetch('name')}", record: owner, as: type
        probe.accepts "record.#{row.fetch('name')}.attached?", record: owner, as: "bool"
        probe.refuses "record.#{row.fetch('name')}", record: owner, as: "::String"
      end
    end

    def self.certify(lean, report, signatures)
      seen = report.fetch("observations")
      lean.decide "agrees", lean.record(
        oneIsOne: seen.fetch("one_is_one"),
        manyIsMany: seen.fetch("many_is_many"),
        oneMissing: seen.fetch("one_missing"),
        manyMissing: seen.fetch("many_missing"),
        emptyOne: seen.fetch("empty_one"),
        emptyMany: seen.fetch("empty_many"),
        filledOne: seen.fetch("filled_one"),
        filledMany: seen.fetch("filled_many")
      ), about: "Each reader gave its proxy and was not nil, and attached? followed whether a blob was there."
      one_attached = signatures.returns("ActiveStorage::Attached::One", "attached?", kind: :instance) == "bool"
      many_attached = signatures.returns("ActiveStorage::Attached::Many", "attached?", kind: :instance) == "bool"
      lean.decide "agrees", lean.record(
        oneIsOne: one_attached, manyIsMany: many_attached, oneMissing: false, manyMissing: false,
        emptyOne: false, emptyMany: false, filledOne: true, filledMany: true
      ), about: "Each written attached? is a bool."
      report.fetch("rows").each do |row|
        type = RETURNS.fetch(row.fetch("kind"))
        written = signatures.returns("::#{row.fetch('owner')}", row.fetch("name"), kind: :instance).to_s
        lean.decide "agrees", lean.record(
          oneIsOne: written == type, manyIsMany: true, oneMissing: written.end_with?("?"), manyMissing: false,
          emptyOne: false, emptyMany: false, filledOne: true, filledMany: true
        ), about: "The written reader of #{row.fetch('owner')}##{row.fetch('name')} is #{type}."
      end
    end

    class << self
      def typed(page)
        files = page.files.select { |path, _| path.start_with?("app/models/") }
        Schema.model_nodes(files, true).flat_map do |owner, nodes|
          next [] unless page.text.match?(/^class ::#{Regexp.escape(owner)}\b/)

          nodes.flat_map do |_, klass|
            declared(klass).map { |row| row.merge(owner:) }
          end
        end.uniq { [_1.fetch(:owner), _1.fetch(:name)] }
      end

      def declared(klass)
        body = klass.body&.body || []
        defined = body.grep(Prism::DefNode).map { _1.name.to_s }
        body.grep(Prism::CallNode).filter_map do |call|
          kind = MACROS[call.name]
          next unless kind && call.receiver.nil?

          name = Schema.literal(call.arguments&.arguments&.first)
          next unless name && !defined.include?(name)

          { name:, kind: }
        end
      end

      def declare(text, methods)
        added = +""
        added << "module ::ActiveStorage\nend\n" unless text.match?(/^module ::ActiveStorage\b/)
        added << "class ::ActiveStorage::Attached\nend\n" unless text.match?(/^class ::ActiveStorage::Attached\b/)
        { "One" => methods.fetch("one"), "Many" => methods.fetch("many") }.each do |kind, names|
          owner = "ActiveStorage::Attached::#{kind}"
          next if text.match?(/^class ::#{Regexp.escape(owner)}\b/)

          body = names.grep(/\A[A-Za-z_]\w*[?!=]?\z/).uniq.sort.map do |name|
            name == "attached?" ? "  def attached?: #{ATTACHED}\n" : "  def #{name}: #{PortableApplication::UNTYPED}\n"
          end.join
          body = "  def attached?: #{ATTACHED}\n" unless body.include?("def attached?:")
          added << "class ::#{owner} < ::ActiveStorage::Attached\n#{body}end\n"
        end
        text + added
      end

      def type_readers(text, owner, rows)
        rows.reduce(text) do |current, row|
          typed = "  def #{row.fetch(:name)}: () -> #{RETURNS.fetch(row.fetch(:kind))}"
          untyped = "  def #{row.fetch(:name)}: #{PortableApplication::UNTYPED}"
          current.gsub(/^(class ::#{Regexp.escape(owner)}\b.*?^end\n)/m) do |block|
            block.sub(untyped, typed)
          end
        end
      end
    end
  end
end

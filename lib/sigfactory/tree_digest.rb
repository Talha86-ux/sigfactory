# frozen_string_literal: true
# rbs_inline: enabled

require "digest"
require "json"
require "prism"

module Sigfactory
  # The body digest of a def: the SHA-256 of its syntax tree, read through a
  # frozen table of node types and fields (tree_digest_form.json). A record
  # of the bodies that were checked is keyed by it, so two bodies share a
  # digest only when the parser reads the same program from them.
  #
  # A digest of the def's tokens was not enough: "x &&= f" and "x = x && f"
  # hold the same tokens in another order of meaning, and a token digest
  # also moved with the Prism version. The tree has neither fault.
  #
  # The table, not Prism::Reflection, says which fields count, so a new
  # Prism with a new field does not move the digests: a node type the table
  # does not know gives no digest, with the reason. A new table is a new
  # form, and a record names the form it was written in. Locations do not
  # count, so whitespace, comments, and moving the def do not; the values
  # that a location carries do: the line of __LINE__, and the encoding of
  # the source. The path of __FILE__ does not count: the same source read
  # from two paths is the same body.
  #
  # Knows Prism and Digest. Knows nothing of gems, records, or markers.
  module TreeDigest
    FORM_FILE = File.expand_path("tree_digest_form.json", File.dirname(__FILE__)) #: String

    # A def that holds syntax the form does not know.
    Unknown = Class.new(StandardError)

    # @rbs!
    #   type field = [Symbol, String, Array[Symbol]?]
    #   self.@form: Hash[String, untyped]?
    #   self.@fields: Hash[Symbol, Array[field]]?

    #: () -> Hash[String, untyped]
    def self.form = @form ||= JSON.parse(File.read(FORM_FILE))

    #: () -> String
    def self.form_name = form.fetch("form")

    # { node type symbol => [[field, kind, flags]] }, read once.
    #: () -> Hash[Symbol, Array[field]]
    def self.fields
      @fields ||= form.fetch("nodes").to_h do |node, fields|
        [node.sub(/Node\z/, "").gsub(/(?<!\A)([A-Z])/, '_\1').downcase.concat("_node").to_sym,
         fields.map { |field, kind, flags| [field.to_sym, kind, flags&.map(&:to_sym)] }]
      end
    end

    # The digest of a def node of a parse result whose source has encoding.
    # Raises Unknown for syntax the form does not know.
    # @rbs node: Prism::Node
    # @rbs encoding: Encoding
    #: (Prism::Node, Encoding) -> String
    def self.of(node, encoding)
      sha = Digest::SHA256.new
      put(sha, form_name)
      put(sha, encoding.name)
      walk(node, sha)
      sha.hexdigest
    end

    # Each item with its length before it, so no two streams of items join
    # into the same bytes.
    # @rbs sha: Digest::SHA256
    # @rbs text: String
    #: (Digest::SHA256, String) -> void
    def self.put(sha, text)
      text = text.b
      sha << "#{text.bytesize}:" << text
    end

    # @rbs node: Prism::Node?
    # @rbs sha: Digest::SHA256
    #: (Prism::Node?, Digest::SHA256) -> void
    def self.walk(node, sha)
      return put(sha, "\0nil") unless node

      fields = self.fields[node.type] or raise Unknown, "syntax the digest form does not know: #{node.class.name.to_s.split('::').last}"
      put(sha, node.type.to_s)
      # The one node whose value is its place: __LINE__ is the line.
      put(sha, node.location.start_line.to_s) if node.type == :source_line_node
      fields.each do |field, kind, flags|
        put(sha, field.to_s)
        node.respond_to?(field) || flags or raise Unknown, "a field the digest form names that this parser lacks: #{node.type}.#{field}"
        # The flags field itself is protected; its predicates are public.
        next put(sha, flags.select { node.public_send(_1) }.join(",")) if flags && kind == "flags"
        value = node.public_send(field)
        case kind
        when "float" then put(sha, [value].pack("G"))
        when "constant_list" then put(sha, value.join(","))
        when "node", "optional_node" then walk(value, sha)
        when "node_list"
          put(sha, "[#{value.size}")
          value.each { walk(_1, sha) }
        else put(sha, value.nil? ? "\0nil" : value.to_s)
        end
      end
    end
  end
end

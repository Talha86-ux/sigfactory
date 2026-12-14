# frozen_string_literal: true

# The body digest of a def: the SHA-256 of its syntax tree, read through a
# frozen table of node types and fields (tree_digest_form.json). It is
# what metrics/premises.lock.json keys a reviewed body by, so two bodies
# share a digest only when the parser reads the same program from them.
#
# A digest of the def's tokens was not enough: "x &&= f" and "x = x && f"
# hold the same tokens in another order of meaning, and a token digest
# also moved with the Prism version (3,715 of 21,237 defs of the locked
# gems got another digest between Prism 1.9 and 2.1). The tree has neither
# fault.
#
# The table, not Prism::Reflection, says which fields count, so a new
# Prism with a new field does not move the digests: a node type the table
# does not know gives no digest, with the reason. A new table is a new
# form, and the lock names the form it was written in. Locations do not
# count, so whitespace, comments, and moving the def do not; the values
# that a location carries do: the line of __LINE__, and the encoding of
# the source. The path of __FILE__ does not count: the same source read
# from two paths is the same body.
#
# Knows Prism and Digest. Knows nothing of gems, the lock, or markers.
require "digest"
require "json"
require "prism"

module TreeDigest
  FORM_FILE = File.expand_path("tree_digest_form.json", __dir__)

  # A def that holds syntax the form does not know.
  Unknown = Class.new(StandardError)

  # Field kinds of Prism::Reflection, by the name the table uses. Locations
  # are not read: they say where, not what.
  KINDS = {
    "NodeField" => "node", "OptionalNodeField" => "optional_node", "NodeListField" => "node_list",
    "ConstantField" => "constant", "OptionalConstantField" => "optional_constant",
    "ConstantListField" => "constant_list", "StringField" => "string", "IntegerField" => "integer",
    "FloatField" => "float", "FlagsField" => "flags"
  }.freeze

  # Fields and flags that are not part of a body, with the reason.
  LEFT_OUT = {
    "SourceFileNode.filepath" => "the path the source was read from, not the source",
    "forced_utf8_encoding?" => "an escape forced the encoding; the bytes and the source encoding say it",
    "forced_binary_encoding?" => "an escape forced the encoding; the bytes and the source encoding say it",
    "forced_us_ascii_encoding?" => "an escape forced the encoding; the bytes and the source encoding say it"
  }.freeze

  def self.form = @form ||= JSON.parse(File.read(FORM_FILE))

  def self.form_name = form.fetch("form")

  # { node type symbol => [[field, kind, flags]] }, read once.
  def self.fields
    @fields ||= form.fetch("nodes").to_h do |node, fields|
      [node.sub(/Node\z/, "").gsub(/(?<!\A)([A-Z])/, '_\1').downcase.concat("_node").to_sym,
       fields.map { |field, kind, flags| [field.to_sym, kind, flags&.map(&:to_sym)] }]
    end
  end

  # The table as the bundle's Prism would write it. Written to
  # tree_digest_form.json once per form; the test holds the file to it.
  def self.from_reflection
    nodes = Prism.constants.sort.filter_map do |constant|
      node = Prism.const_get(constant)
      next unless node.is_a?(Class) && node < Prism::Node
      fields = Prism::Reflection.fields_for(node).filter_map do |field|
        kind = KINDS[field.class.name.split("::").last] or next
        next if LEFT_OUT.key?("#{constant}.#{field.name}")
        next [field.name.to_s, kind] unless kind == "flags"
        [field.name.to_s, kind, field.flags.map(&:to_s).reject { LEFT_OUT.key?(_1) }]
      end
      [constant.to_s, fields]
    end
    { "form" => "tree-1", "written_from" => "prism #{Prism::VERSION}", "left_out" => LEFT_OUT, "nodes" => nodes.to_h }
  end

  # The digest of a def node of a parse result whose source has encoding.
  # Raises Unknown for syntax the form does not know.
  def self.of(node, encoding)
    sha = Digest::SHA256.new
    put(sha, form_name)
    put(sha, encoding.name)
    walk(node, sha)
    sha.hexdigest
  end

  # Each item with its length before it, so no two streams of items join
  # into the same bytes.
  def self.put(sha, text)
    text = text.b
    sha << "#{text.bytesize}:" << text
  end

  def self.walk(node, sha)
    case node
    when Prism::Node
      fields = self.fields[node.type] or raise Unknown, "syntax the digest form does not know: #{node.class.name.split('::').last}"
      put(sha, node.type.to_s)
      # The one node whose value is its place: __LINE__ is the line.
      put(sha, node.location.start_line.to_s) if node.type == :source_line_node
      fields.each do |field, kind, flags|
        put(sha, field.to_s)
        node.respond_to?(field) || flags or raise Unknown, "a field the digest form names that this parser lacks: #{node.type}.#{field}"
        # The flags field itself is protected; its predicates are public.
        next put(sha, flags.select { node.public_send(_1) }.join(",")) if kind == "flags"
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
    when nil then put(sha, "\0nil")
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort "Usage: tree_digest.rb write" unless ARGV == ["write"]
  form = TreeDigest.from_reflection
  # One node type a line, so a new form reads as a diff of the node types.
  head = form.except("nodes").map { |key, value| "  #{JSON.generate(key)}: #{JSON.generate(value)}" }
  nodes = form.fetch("nodes").map { |node, fields| "    #{JSON.generate(node)}: #{JSON.generate(fields)}" }
  File.write(TreeDigest::FORM_FILE, "{\n#{head.join(",\n")},\n  \"nodes\": {\n#{nodes.join(",\n")}\n  }\n}\n")
end

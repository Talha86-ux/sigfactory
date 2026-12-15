# frozen_string_literal: true

# Writes the frozen table that the body digest of a def reads the syntax
# tree through (lib/sigfactory/tree_digest_form.json), from the Prism of
# the bundle. The digest itself is Sigfactory::TreeDigest, in lib/, since
# the gem compares bodies with it too; TreeDigest here is that module.
#
# A new table is a new form: every digest written in the old one is
# refused, not read. Write one only when the syntax of a body that a
# premise names is not in the table.
#
# Knows Prism::Reflection. Knows nothing of gems, the lock, or markers.
require "json"
require "prism"
require_relative "../../lib/sigfactory/tree_digest"

TreeDigest = Sigfactory::TreeDigest

module TreeDigestForm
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
end

if $PROGRAM_NAME == __FILE__
  abort "Usage: tree_digest.rb write" unless ARGV == ["write"]
  form = TreeDigestForm.from_reflection
  # One node type a line, so a new form reads as a diff of the node types.
  head = form.except("nodes").map { |key, value| "  #{JSON.generate(key)}: #{JSON.generate(value)}" }
  nodes = form.fetch("nodes").map { |node, fields| "    #{JSON.generate(node)}: #{JSON.generate(fields)}" }
  File.write(TreeDigest::FORM_FILE, "{\n#{head.join(",\n")},\n  \"nodes\": {\n#{nodes.join(",\n")}\n  }\n}\n")
end

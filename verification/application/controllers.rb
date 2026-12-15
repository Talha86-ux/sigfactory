# frozen_string_literal: true

# The controllers of an application, read from its files: each class under
# app/controllers/ that one class body defines and that descends, through
# such classes, from a base of Action Controller. The contracts of
# controllers and requests, and the skeleton stage, read the same list.
#
# Boundary: this file reads source text. It loads no gem of the
# application and writes no signature.

require_relative "../models/portable_schema"

module Controllers
  BASES = %w[ActionController::Base ActionController::API].freeze

  def self.of(files)
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/controllers/") }, true)
    rows = {}
    loop do
      base = rows.size
      groups.each do |name, entries|
        next unless entries.one? && !rows.key?(name)
        path, node = entries.first
        parent = node.superclass&.slice&.delete_prefix("::")
        next unless BASES.include?(parent) || rows.key?(parent)
        rows[name] = { owner: name, parent:, path:, line: node.location.start_line }
      end
      break if rows.size == base
    end
    rows.values
  end
end

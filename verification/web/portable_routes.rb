# frozen_string_literal: true

# The signature of one path helper, from the shape the routes contract
# observed: its required keys, whether its path has a format segment, and
# the query keys it takes. The routes contract
# (contracts/gems/actionpack/routes) writes these signatures on the
# controllers, and the contracts and stages that give the same helpers to
# other classes write them with the same text from here.
#
# Boundary: this file writes method types from plain values. It reads no
# file and loads no gem.

module PortableRoutes
  PATH_ARGUMENT = "(::String | ::Integer | ::ActionDispatch::Routing::_PathParameter)"
  FORMAT_ARGUMENT = "(::String | ::Symbol)?"
  # A path key and a query key, as the routes contract reads them.
  IDENT = /\A[a-z_]\w*\z/
  KEY = /\A[a-z_][a-z_0-9]*\z/

  def self.overloads(helper)
    required = helper.fetch("required")
    valid_keys = required.all? { |key| key.match?(IDENT) && !%w[format anchor].include?(key) }
    raise "Invalid path keywords" unless required.uniq == required && valid_keys
    positional = Array.new(required.size, PATH_ARGUMENT)
    query_keys = helper.fetch("query_keys")
    unless query_keys.uniq == query_keys && query_keys.all? { |key| KEY.match?(key) } &&
        (query_keys & (required + %w[format anchor])).empty?
      raise "Invalid query keywords"
    end
    options = ["?anchor: ::String?", *query_keys.map { |key| "?#{key}: ::String" }]
    format = "format: #{FORMAT_ARGUMENT}"
    base = positional + (helper.fetch("format_segment") ? ["?#{FORMAT_ARGUMENT}"] : []) + options
    overloads = [base, positional + [format] + options]
    if required.any?
      keywords = required.map { |key| "#{key}: #{PATH_ARGUMENT}" }
      overloads << keywords + ["?#{format}"] + options
    end
    overloads.map { "(#{_1.join(', ')}) -> ::String" }
  end
end

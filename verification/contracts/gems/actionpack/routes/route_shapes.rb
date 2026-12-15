# frozen_string_literal: true

# The signature of one route helper, written and read back. `overloads`
# writes it from the shape the routes contract observed: its required
# keys, whether its path has a format segment, and the query keys it
# takes. The routes contract writes these on the controllers, and the
# contracts that give the same helpers to other classes write them with
# the same text from here. The rest reads the two sides of a helper as the
# Lean model of the routes contract takes them: the helper of a row the
# conformance saw (name, required keys, format segment), and the shape of
# each overload that a contract wrote for it. The routes contract and the
# integration contract both decide `sameCases` on these, so the text Lean
# gets is made here once, from the same types the helpers are written with.
#
# Boundary: it reads RBS method types and plain rows, and writes method
# types and Lean terms. It reads no file and no report.

module RouteShapes
  PATH_PARAMETER = "::String | ::Integer | ::ActionDispatch::Routing::_PathParameter"
  PATH_ARGUMENT = "(#{PATH_PARAMETER})".freeze
  FORMAT = "(::String | ::Symbol)?"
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
    format = "format: #{FORMAT}"
    base = positional + (helper.fetch("format_segment") ? ["?#{FORMAT}"] : []) + options
    overloads = [base, positional + [format] + options]
    if required.any?
      keywords = required.map { |key| "#{key}: #{PATH_ARGUMENT}" }
      overloads << keywords + ["?#{format}"] + options
    end
    overloads.map { "(#{_1.join(', ')}) -> ::String" }
  end

  def self.names(values)
    "[" + values.map { quoted(_1) }.join(", ") + "]"
  end

  def self.helper(row)
    "(#{quoted(row.fetch('name'))}, #{names(row.fetch('required'))}, #{row.fetch('format_segment')})"
  end

  def self.quoted(value)
    raise "Invalid route name" unless value.match?(/\A[a-z_]\w*\z/)
    value.dump
  end

  def self.shape(annotation, query_keys, order = [])
    fn = annotation.type
    raise "Changed route return" unless fn.return_type.to_s == "::String"
    raise "Unsupported route parameter shape" if annotation.block || annotation.type_params.any? ||
      fn.forwarding || fn.rest_positionals || fn.rest_keywords || fn.trailing_positionals.any?
    valid = fn.required_positionals.all? { _1.type.to_s == PATH_PARAMETER } &&
      fn.optional_positionals.size <= 1 && fn.optional_positionals.all? { _1.type.to_s == FORMAT } &&
      fn.required_keywords.all? { |key, param| param.type.to_s == (key == :format ? FORMAT : PATH_PARAMETER) } &&
      fn.optional_keywords.all? { |key, param| { anchor: "::String?", format: FORMAT }.fetch(key) { "::String" if query_keys.include?(key.to_s) } == param.type.to_s }
    raise "Changed route parameter types" unless valid
    # A keyword set has no order; list it in the route's key order, which the
    # model keeps, so a nested route compares key for key.
    needed = names(fn.required_keywords.keys.map(&:to_s).sort_by { [order.index(_1) || order.size, _1] })
    keys = fn.optional_keywords.keys.map(&:to_s)
    optional = names((%w[anchor format] & keys) + (keys - %w[anchor format]).sort)
    "(#{fn.required_positionals.length}, #{fn.optional_positionals.any?}, #{needed}, #{optional})"
  end
end

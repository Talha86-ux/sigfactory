# frozen_string_literal: true

# The two sides of one route helper as the Lean model of the routes
# contract reads them: the helper of a row the conformance saw (name,
# required keys, format segment), and the shape of each overload that a
# contract wrote for it. The routes contract and the integration contract
# both decide `sameCases` on these, so the text Lean gets is made here once.
#
# Boundary: it reads RBS method types and plain rows, and writes Lean
# terms. It reads no file and no report.

module RouteShapes
  PATH_PARAMETER = "::String | ::Integer | ::ActionDispatch::Routing::_PathParameter"
  FORMAT = "(::String | ::Symbol)?"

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

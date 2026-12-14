# frozen_string_literal: true

# Emit only individually loaded single-symbol queries. Neither a partial
# select nor a grouped relation promises a complete record or a scalar count.
require "json"

module QueryContracts
  def self.render(rows)
    [%w[all Order], %w[scope Customer]].map do |via, owner|
      methods = rows.select { _1.fetch("via") == via && _1["samples"] }.map do |row|
        name = row.fetch("key").last
        raise unless name.match?(/\A[a-z_]\w*\z/) && row.fetch("empty").include?("must contain arguments")
        symbols = row.fetch("samples").map do |sample|
          symbol = sample.fetch("symbol")
          raise unless symbol.match?(/\A[a-z_]\w*\z/) && sample.fetch("records") >= 0
          ":#{symbol}"
        end
        raise if symbols.empty? || symbols.uniq.size != symbols.size
        "  def #{"self." if via == "all"}#{name}: (#{symbols.join(' | ')}) -> ::ActiveRecord::Relation"
      end
      raise if methods.empty?
      header = via == "all" ? "class ::#{owner}" : "interface ::#{owner}::_OrderQueries"
      [header, *methods, "end"].join("\n")
    end.join("\n\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  rows = JSON.parse(File.read("#{root}/query_conformance.json")).fetch("rows")
  scopes = File.read("#{root}/test_scopes.rbs")
  marker = "::OrderListing & ::Customer::_OrderCreation"
  raise unless scopes.scan(marker).one?
  File.write("#{root}/query_scopes.rbs", scopes.sub(marker, "#{marker} & ::Customer::_OrderQueries"))
  File.write("#{root}/queries.rbs", QueryContracts.render(rows))
end

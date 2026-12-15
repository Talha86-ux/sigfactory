# frozen_string_literal: true

# The pipeline's signatures of the models as the schema reader scanned
# them: a class a model, with a reader for each column and association
# that the scan typed, and the collection interface of each plain has_many.
#
# Boundary: it takes the scan's report and writes RBS text. The reading of
# the schema and the class bodies is readers/schema.rb's.

require_relative "../readers/schema"

module Pipeline
  module Models
    # The line that declares a generated model, whichever class it inherits.
    def self.header(text, name)
      text[/^class #{Regexp.escape(name)} < ::[A-Z][\w:]*$/] or raise "Missing generated declaration #{name}"
    end

    def self.render(report)
      base = report.fetch(:base, "ApplicationRecord")
      text = +"module ::ActiveRecord\nend\nclass ::ActiveRecord::Base\nend\n"
      text << "class ::ApplicationRecord < ::ActiveRecord::Base\nend\n" if base == "ApplicationRecord"
      targets = []
      namespaces = report[:models].flat_map { |row| parts = row[:owner].split("::"); (1...parts.size).map { parts.first(_1).join("::") } }
      namespaces.uniq.each { text << "module ::#{_1}\nend\n" }
      report[:models].each do |row|
        text << "class ::#{row[:owner]} < ::#{base}\n"
        (row[:columns] + row[:associations]).each do |reader|
          next unless reader[:type]
          text << "  def #{reader[:name]}: () -> #{reader[:type]}\n"
          targets << reader[:target] if Schema.direct_collection?(reader)
        end
        text << "end\n"
      end
      targets.uniq.each do |target|
        text << "interface ::#{target}::_Rows\n#{collection_readers(target)}end\n"
      end
      text
    end

    def self.collection_readers(target)
      <<~RBS.lines.map { "  #{_1}" }.join
        def find: () { (::#{target}) -> boolish } -> ::#{target}?
        def any?: () { (::#{target}) -> boolish } -> bool
                | () -> bool
        def map: [A] () { (::#{target}) -> A } -> ::Array[A]
        def count: () -> ::Integer
      RBS
    end
  end
end

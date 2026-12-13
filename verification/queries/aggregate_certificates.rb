# frozen_string_literal: true

# Translate both public and intermediate result unions from fresh RBS
# parses. Require literal zero for precision as well as scalar coverage.
require_relative "../models/model_certificates"

module AggregateCertificates
  def self.arms(type)
    raise "Expected sum union" unless type.is_a?(RBS::Types::Union)
    type.types.map do |arm|
      case arm.to_s
      when "::Money[::Integer]" then ".wrapper"
      when "0" then ".zero"
      when "::Integer" then ".integer"
      else raise "Unsupported sum result"
      end
    end
  end

  def self.render(text)
    results = [ModelCertificates.result(text, "::Coupon::_Paid", :sum, :total),
               ModelCertificates.result(text, "::Coupon::OrdersAssociationExtension", :paid_total)]
    proofs = results.map.with_index do |type, i|
      literal = "[#{arms(type).join(', ')}]"
      <<~LEAN
        theorem covers_#{i} : ∀ p, admitted #{literal} (scalar p) :=
          (soundIff _).mpr (by decide)
        theorem exact_#{i} (v : Value) :
            admitted #{literal} v ↔ ∃ p, scalar p = v := exactRange v
      LEAN
    end
    ["import Aggregate", "open Sigfactory.Aggregate", *proofs].join("\n")
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  File.write("#{root}/ShopSum.lean", AggregateCertificates.render(File.read("#{root}/scoped.rbs")))
end

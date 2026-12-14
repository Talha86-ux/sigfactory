# frozen_string_literal: true

# Runs parallel assignment on CRuby with the tuples the model prints: a
# short tuple, one that matches, a long one, and one of other types. Each
# case builds an object whose constructor assigns three instance
# variables from its helper, and reads them back. It loads no gem and no
# application.

require_relative "../../conformance"

# A class of the contract's shape. The helper hands back the tuple the case gives.
class ReceiptCaption
  attr_reader :prefix, :text, :ready

  def initialize(result)
    @prefix, @text, @ready = describe(result)
  end

  private

  def describe(result)
    result
  end
end

Contracts::Conformance.run("objects", application: false) do |check|
  tuples = { "short" => ["a", "b"], "normal" => ["a", "b", true],
             "extra" => ["a", "b", true, 1], "wrong" => ["a", 2, false] }
  check.cases(tuples) do |_key, tuple|
    object = ReceiptCaption.new(tuple)
    [object.prefix, object.text, object.ready].map { _1 == true || _1 == false ? "Bool" : _1.class.name }.join(" ")
  end
end

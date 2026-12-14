# frozen_string_literal: true

# Runs each case the Lean model prints on a constant of CRuby: an array of
# one string, frozen or not, then an append, an edit of its strings in
# place, or a rebind to a frozen array of one integer. The answer is the
# kinds of the elements the constant holds after the step. It loads
# nothing but Ruby, and no application.

require_relative "../../conformance"

Contracts::Conformance.run("constants", application: false) do |check|
  kinds = { Integer => "integer", String => "string" }
  inputs = %w[false true].product(%w[append edit rebind]).to_h { ["#{_1} #{_2}", [_1 == "true", _2]] }
  check.cases(inputs) do |_key, (frozen, operation)|
    owner = Module.new
    value = [+"a"]
    value.freeze if frozen
    owner.const_set(:SAMPLES, value)
    check.observing do
      case operation
      when "append"
        appended = begin
          owner.const_get(:SAMPLES) << 3
          true
        rescue FrozenError
          false
        end
        check.holds("an append raises FrozenError exactly on a frozen array") { appended != frozen }
      when "edit"
        owner.const_get(:SAMPLES).first << "b"
        check.holds("an edit in place changes the string the constant holds") { owner.const_get(:SAMPLES).first == "ab" }
      when "rebind"
        owner.send(:remove_const, :SAMPLES)
        owner.const_set(:SAMPLES, [3].freeze)
      end
    end
    owner.const_get(:SAMPLES).map { kinds.fetch(_1.class) }.join(",")
  end
end

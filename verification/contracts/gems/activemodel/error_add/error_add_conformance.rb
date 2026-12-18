# frozen_string_literal: true

# Adds errors to a plain Active Model object: with the attribute alone,
# with a type, with a message, and with strict:. It hands the contract
# the class of what each call gave and whether it is the error the
# object holds last.

require_relative "../../../conformance"

Contracts::Conformance.run("error_add", plan: :required) do |check|
  require "active_model"
  holder = Class.new do
    include ActiveModel::Validations
    attr_accessor :label
    def self.name = "PlainForErrorAdd"
  end

  seen = check.observing do
    give = lambda do |*args, **options|
      object = holder.new
      given = object.errors.add(*args, **options)
      [given.class.name, given.equal?(object.errors.objects.last)]
    end
    strict = begin
      holder.new.errors.add(:label, :blank, strict: true)
      "returned"
    rescue ActiveModel::StrictValidationFailed
      "raised"
    end
    found = { "plain" => give.(:label), "typed" => give.(:label, :blank), "message" => give.(:label, message: "is missing"), "strict" => strict }
    check.holds("each add that returns gives the ActiveModel::Error it appended") { found.except("strict").values.all? { _1 == ["ActiveModel::Error", true] } }
    found
  end
  check.saw(**seen.transform_keys(&:to_sym))
end

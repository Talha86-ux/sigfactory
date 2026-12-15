# frozen_string_literal: true

# The cases column_writers_conformance.rb runs, and how it calls a writer
# for one of them. It loads nothing, so a test can call it on a made-up
# model with no Active Record.
#
# The writer is called with public_send, as assign_attributes calls it.
# An assignment expression (`record.label = value`) gives the assigned
# value whatever the writer returns, so it would observe nothing.

module ColumnWriterCalls
  # Each case: the attributes the record is built with, the column, and
  # the value handed to its writer. nil over a filled column must clear it.
  CASES = {
    "label_built" => [{}, :label, "built"],
    "label_empty" => [{}, :label, ""],
    "label_cleared" => [{ label: "built" }, :label, nil],
    "count_3" => [{}, :count, 3],
    "count_cleared" => [{ count: 3 }, :count, nil]
  }.freeze

  # What the writer returned, what the column holds after it, and whether
  # the record matches one built from the same hash with the key in it.
  # inspect tells nil from the empty string.
  def self.answer(model, start, column, value)
    record = model.new(start)
    returned = record.public_send(:"#{column}=", value)
    matches_hash = record.attributes == model.new(start.merge(column => value)).attributes
    "#{returned.inspect}:#{record.public_send(column).inspect}:#{matches_hash}"
  end
end

# frozen_string_literal: true

# The contract of what a record's column writer (`column=`) changes: the
# attribute it writes, and the reader of a belongs_to whose key is that
# attribute, which loads its target again on the next read. No other
# reader of the record gives another value after the write. README.md
# beside this file says what it stands on.
#
# Boundary: this file reads what the conformance saw. It writes no
# signature: the gem takes a call of a column writer in the app's code as
# a change of those readers alone, where a read of a reader is tested
# before the call and read after it. It loads no gem;
# column_writes_conformance.rb runs writers and readers on the bundle's
# own Active Record.

require_relative "../../../contract"

module Contracts
  class ColumnWrites < Contract
    about "A column writer of Active Record changes what the column's reader gives and what the reader of a belongs_to whose key is the column gives, and no other reader of the record."

    WRITE = "ActiveRecord::AttributeMethods::Write#_write_attribute"

    stands_on "activerecord",
      "lib/active_record/attribute_methods/write.rb" => [
        'ActiveRecord::AttributeMethods::Write::ClassMethods#define_method_attribute=: "  _write_attribute(#{attr_name_expr}, value)" <<',
        "ActiveRecord::AttributeMethods::Write#_write_attribute: @attributes.write_from_user(attr_name, value)"
      ],
      "lib/active_record/readonly_attributes.rb" => [
        "ActiveRecord::ReadonlyAttributes::HasReadonlyAttributes#_write_attribute: raise ReadonlyAttributeError.new(attr_name)"
      ],
      "lib/active_record/associations/builder/association.rb" => [
        "ActiveRecord::Associations::Builder::Association.define_readers: association.reader"
      ],
      "lib/active_record/associations/singular_association.rb" => [
        "ActiveRecord::Associations::SingularAssociation#reader: reload"
      ],
      "lib/active_record/associations/association.rb" => [
        "ActiveRecord::Associations::Association#stale_target?: loaded? && @stale_state != stale_state"
      ],
      "lib/active_record/associations/belongs_to_association.rb" => [
        "ActiveRecord::Associations::BelongsToAssociation#stale_state: owner._read_attribute(foreign_key) { |n| owner.send(:missing_attribute, n, caller) }"
      ]
    stands_on "activemodel",
      "lib/active_model/attribute_set.rb" => [
        "ActiveModel::AttributeSet#write_from_user: @attributes[name] = self[name].with_value_from_user(value)"
      ]
    at_run_time "@attributes", free: "the record's own attribute set, which the writer changes at the one name it was given"
    at_run_time "reflection.foreign_key", assumed: "the key of a belongs_to is the column the facts name for it"
    # It writes columns of records of its own in memory and reads the
    # readers before and after each write.
    observed_by "column_writes_conformance"
    assumes "no file of the app defines the column writer, _write_attribute, or the belongs_to reader again, and no module the app or a gem puts in front of Active Record's does",
      "the reader of a has_one, which can read through a belongs_to of the record, is taken as changed by every column writer"

    BY = [WRITE,
          "ActiveRecord::AttributeMethods::Write::ClassMethods#define_method_attribute=",
          "ActiveRecord::ReadonlyAttributes::HasReadonlyAttributes#_write_attribute",
          "ActiveModel::AttributeSet#write_from_user",
          "ActiveRecord::Associations::Builder::Association.define_readers",
          "ActiveRecord::Associations::SingularAssociation#reader",
          "ActiveRecord::Associations::Association#stale_target?",
          "ActiveRecord::Associations::BelongsToAssociation#stale_state"].freeze
    writes WRITE, by: BY

    # What the conformance must see after each write.
    SEEN = {
      "column" => true, # the written column's reader gives the new value
      "other_column" => true, # another column's reader gives what it gave
      "kept_target" => true, # a loaded belongs_to whose key was not written gives the same record, with no query
      "new_target" => true, # a loaded belongs_to whose key was written gives the row of the new key
      "nil_target" => true # a loaded belongs_to whose key was written nil gives nil
    }.freeze

    def self.write(page)
      page.observed(**SEEN)
    end

    # ColumnWrites.lean holds what the conformance saw after each write
    # to the model: the written column and the belongs_to keyed by it
    # changed, and the other readers did not.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      lean.decide "agrees", lean.list(SEEN.keys.map { seen.fetch(_1) == true ? "true" : "false" }),
        about: "A column write changed the column and the belongs_to keyed by it, and no other reader."
    end
  end
end

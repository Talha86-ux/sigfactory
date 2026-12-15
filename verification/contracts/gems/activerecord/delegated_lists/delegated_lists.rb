# frozen_string_literal: true

# Pass the application's declared delegates to the reader contract.
# This step neither stores records nor writes signatures.
require_relative "../../../contract"

module Contracts
  class DelegatedLists < Contract
    about "The classes each model lists for a delegated type and the reader names the application gives them."
    after "mailbox_mail"

    stands_on "activerecord",
      "lib/active_record/delegated_type.rb" => [
        "ActiveRecord::DelegatedType#define_delegated_type_methods: define_singleton_method \"\#{role}_types\" do",
        "ActiveRecord::DelegatedType#define_delegated_type_methods: types.map(&:to_s)"
      ]
    at_run_time "the names passed to delegated_type", guarded: "the application reports the list on each model with a polymorphic role"
    observed_by "delegated_lists_conformance", on: :application

    def self.write(page)
      page.note(lists: page.observed.fetch("lists"))
    end
  end
end

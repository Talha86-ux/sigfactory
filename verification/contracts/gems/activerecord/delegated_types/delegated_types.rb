# frozen_string_literal: true

# The contract of the readers that delegated_type makes for each class it
# lists: `page?` says whether the record's type column names Page, and
# `page` gives the record's delegate when it does and nil when it does
# not. README.md beside this file says what it stands on.
#
# Boundary: this file reads what the conformance saw on the shop and the
# lists the application holds, as the gem reads them
# (pipeline/app_facts.rb), and writes signatures. It loads no gem of
# the application; delegated_types_conformance.rb loads the shop's.

require_relative "../../../contract"

module Contracts
  class DelegatedTypes < Contract
    about "The readers delegated_type makes for each listed class: <singular>? is a bool, and <singular> is the delegate when the type column names that class and nil when it does not."
    after "mailbox_mail"

    # delegated_type is a polymorphic belongs_to and a method maker. The
    # maker defines, for each listed name, a predicate that compares the
    # type column with the name and a reader that calls the association
    # reader only when the predicate holds.
    stands_on "activerecord",
      "lib/active_record/delegated_type.rb" => [
        "ActiveRecord::DelegatedType#delegated_type: belongs_to role, options.delete(:scope), **options, polymorphic: true",
        "ActiveRecord::DelegatedType#delegated_type: define_delegated_type_methods role, types: types, options: options",
        "ActiveRecord::DelegatedType#define_delegated_type_methods: role_type = options[:foreign_type] || \"\#{role}_type\"",
        "ActiveRecord::DelegatedType#define_delegated_type_methods: types.map(&:to_s)",
        "ActiveRecord::DelegatedType#define_delegated_type_methods: define_singleton_method \"\#{role}_types\" do",
        "ActiveRecord::DelegatedType#define_delegated_type_methods: scope_name = type.tableize.tr(\"/\", \"_\")",
        "ActiveRecord::DelegatedType#define_delegated_type_methods: define_method query do",
        "ActiveRecord::DelegatedType#define_delegated_type_methods: public_send(role_type) == type",
        "ActiveRecord::DelegatedType#define_delegated_type_methods: define_method singular do",
        "ActiveRecord::DelegatedType#define_delegated_type_methods: public_send(role) if public_send(query)"
      ],
      # The association reader finds the class by the name the type
      # column holds, from the root, as constantize does.
      "lib/active_record/associations/belongs_to_polymorphic_association.rb" => [
        "type.presence && owner.class.polymorphic_class_for(type)"
      ],
      "lib/active_record/inheritance.rb" => [
        "def polymorphic_class_for(name)"
      ]
    at_run_time "the type column and the association reader", assumed: "a record's <role>_type and <role> are the column reader and the association reader " \
      "that Active Record makes, and the model keeps store_full_class_name, so the column holds the full name of the class"
    at_run_time "the classes each list names", free: "a stored name outside the list makes every predicate false and every reader nil; " \
      "the role's own reader gives that record, which is why the role stays untyped"
    observed_by "delegated_types_conformance"
    assumes "no file of the application defines <role> or <role>_type again on a model with delegated_type",
      "no model with delegated_type sets store_full_class_name to false"

    GENERATOR = "ActiveRecord::DelegatedType#define_delegated_type_methods"
    PREDICATE = "() -> bool"

    gives "%{model}#%{singular}?", PREDICATE, by: [GENERATOR], generator: GENERATOR, expands: "delegated_types",
      defined_by: "define_method query do", shape: "()"
    # The association reader gives a record of the class the column
    # names, or of one of its subclasses, which store the base class's
    # name.
    gives "%{model}#%{singular}", "() -> ::%{listed}?",
      by: [GENERATOR, "ActiveRecord::Associations::BelongsToPolymorphicAssociation#klass", "ActiveRecord::Inheritance::ClassMethods#polymorphic_class_for"],
      generator: GENERATOR, expands: "delegated_types", defined_by: "define_method singular do", shape: "()"

    # What the conformance must see on its own models: the singular that
    # Active Record makes of each listed name, and for each stored
    # delegate the answers of sigfactory_carton?, sigfactory_carton,
    # sigfactory_parcels_pouch?, and sigfactory_parcels_pouch, with the
    # class the role's own reader gives. A subclass stores its base class's name; a class outside the
    # list makes both predicates false.
    SEEN = {
      "singulars" => { "SigfactoryCarton" => "sigfactory_carton", "SigfactoryParcels::Pouch" => "sigfactory_parcels_pouch" },
      "answers" => {
        "carton" => [true, "SigfactoryCarton", false, "NilClass", "SigfactoryCarton"],
        "crate" => [true, "SigfactoryCrate", false, "NilClass", "SigfactoryCrate"],
        "pouch" => [false, "NilClass", true, "SigfactoryParcels::Pouch", "SigfactoryParcels::Pouch"],
        "sack" => [false, "NilClass", false, "NilClass", "SigfactorySack"],
        "none" => [false, "NilClass", false, "NilClass", "NilClass"]
      }
    }.freeze

    # The lists the booted application holds, as the gem reads them
    # (Reflect's "delegated_types" expansion, from <role>_types on each
    # model): each model with delegated_type, and each listed class with
    # the singular of its readers.
    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
      lists = page.app_facts("delegated_types").group_by { _1.fetch("model") }
        .transform_values { |rows| rows.map { _1.slice("listed", "singular") }.uniq.sort_by { _1.fetch("listed") } }
      rbs = +""
      lists.sort.each do |model, rows|
        next unless page.text.match?(/^class ::#{Regexp.escape(model)}\b/)

        lines = rows.flat_map do |row|
          singular = row.fetch("singular")
          ["  def #{singular}?: #{PREDICATE}", "  def #{singular}: () -> ::#{row.fetch("listed")}?"]
        end
        rbs << "class ::#{model}\n#{lines.join("\n")}\nend\n"
      end
      page.note(models: lists.keys.sort)
      page.add(rbs) unless rbs.empty?
    end

    # DelegatedTypes.lean holds each stored delegate the conformance read
    # to the model: a reader gave the role's record when its predicate
    # held, nil when it did not, and the record is of the listed class.
    def self.certify(lean, report, _signatures)
      answers = report.fetch("observations").fetch("answers")
      flag = ->(value) { value == true ? "true" : "false" }
      rows = SEEN.fetch("answers").keys.map do |name|
        first, first_class, second, second_class, role = answers.fetch(name)
        lean.tuple(flag.(first), lean.string(first_class.to_s), flag.(second), lean.string(second_class.to_s), lean.string(role.to_s))
      end
      lean.decide "agrees", lean.list(rows), about: "Each delegated reader gave the role's record of the listed class when its predicate held, and nil else."
    end

    def self.examples(probe, _report)
      probe.with(ruby: "class DelegatedBox\nend\nclass DelegatedHolder\nend\n",
        rbs: "class DelegatedBox\nend\nclass DelegatedHolder\n  def box?: #{PREDICATE}\n  def box: () -> ::DelegatedBox?\nend\n")
      probe.accepts "holder.box?", holder: "::DelegatedHolder", as: "bool"
      probe.accepts "holder.box", holder: "::DelegatedHolder", as: "::DelegatedBox?"
      probe.refuses "holder.box", holder: "::DelegatedHolder", as: "::DelegatedBox"
    end
  end
end

# Concerns

A model concern of the application with `included` and `class_methods`: the scope it installs in each host, the class method that gives the model's human name, and the instance method that puts that name and a reader into a String.

```ruby
module Stamped
  extend ActiveSupport::Concern
  included do
    scope :newest_first, -> { order(id: :desc) }
  end
  class_methods do
    def stamp_prefix = model_name.human
  end
  def stamp = "#{self.class.stamp_prefix} #{id}"
end
```

## What it writes

- The concern's module, with `included`, `class_methods`, and the instance method as `::String`, and its `ClassMethods` module.
- Interfaces for what the concern's code calls: the reader on a record (`_Record`), the class method and `model_name` on the class (`_Class`, `_Name`), the order of the scope (`_Scope`), and the `scope` call of the included block (`_Install`).
- The reader of `_Record` gives the union of what the reader gives on each host. The class method and `human` give `top`: a translation can be an Array.
- Each host that includes the concern with a literal `include` gets the concern, its class methods, `model_name`, and the scope, which gives the host's own query.
- A subclass of a host with an empty body inherits the concern. Where the host is a single-table root with the standard discriminator, the subclass's scope gives the subclass's own query, with `where`, `order`, `limit`, `includes`, and `first!` of the parent's query for the subclass.
- A note for the checker at the end of the concern's `class_methods do` line in a copy of the checked file: `# @implements ::Stamped::ClassMethods`.
- For a concern that one model alone includes, a method of `class_methods do` whose body is a reader the signatures give that model's class with no arguments, such as a scope, or one call with no arguments on what that reader gives, gets that type as a class method of the model (`def self.name`). The concern's own `ClassMethods` stays as the pipeline declares it; a method the class declares stands before the extended module's. Any other body, and a concern of several models, stays untyped. `examples` shows the model's method give that type and no other.
- A concern of another shape, a scope name that a model's class methods already take, a host that is not one model file, a host that defines a method of the concern, and a subclass with a body stay unresolved.

## What it stands on

- The marker lines of `stands_on` in the locked Active Model (`human`), Active Support (`Concern`), and I18n (`translate`).
- The part `single_table`: the single-table lines of Active Record, the same lines that the model query stage stands on. Without them a subclass keeps the parent's query.
- The model facts come from the model query stage: each host's reader type (`pluck_types`), its order columns, and whether it has a single-table column. The contract reads them from that stage's report, and the signatures of that stage give the parent's query that a subclass narrows.
- The small readers of a scope body are in [`readers/body_calls.rb`](../../../../readers/body_calls.rb) (`BodyCalls.single`, `implicit_call?`, `keywords`).
- `concerns_conformance.rb` installs a concern of its own in two hosts and a single-table subclass, on tables in memory. It sees the included scope order each host's records, the class and instance methods be the concern's, the class method give an Array where the translation is one and the instance method a String, and a model without the concern have neither. Where the part stands, it reads the scope through a subclass: the subclass's and its descendants' records, no parent's or sibling's, each loaded as its class, and a sibling refused by the subclass's decoder. It hands the contract what it saw and the class methods of a model, which no scope may take as a name.

## Why it is right

`Concerns.lean` proves that a shared reader is safe on every host exactly when the checker `check` accepts it, that a safe reader must admit every type that a host gives, and that a host with no reader makes every shared reader unsafe. It also proves that a record that a narrowed subclass's query loads is the subclass or one of its descendants.

`certify` in `concerns.rb` states, for each concern, that the shared reader as the written `_Record` declares it is safe on the hosts' own reader types, and, for each narrowed subclass, that its loaded records are compatible.
`concerns_certificate_test.rb` shows that Lean refuses a shared reader narrowed in the RBS alone, and a host whose reader type is left out of the shared one.

## What it assumes

- The model hosts are literal in the scanned source.
- Standard Concern, schema, and model name dispatch.
- No later overrides or dynamically loaded hosts.
- The narrowing requires ordinary single-table inheritance.

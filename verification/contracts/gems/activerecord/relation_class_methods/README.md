# Relation class methods

A model's public class methods called on its relation, run scoped to that relation.

## What it writes

It is a contract of the model queries ([the form](../../../README.md#a-contract-of-the-model-queries)): it writes no line itself. It puts members on the relation sheet (`_Query`) of each model, and the model query stage writes the sheets.

For each public class method (`def self.labelled`) declared in the model's class body whose name is a plain method identifier and not `new`, not hidden by `private_class_method`, and not already answered by `ActiveRecord::Relation` or `ActiveRecord::Associations::CollectionProxy`:

- `def labelled: (*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped` on `::Model::_Query`.

It also forwards `ActiveRecord::Delegation::ClassSpecificRelation#method_missing`: the gem ships it as a contract that stands on the same bodies, and where it stands in an app, the gem marks the copy on a relation and on a collection proxy with `%a{forwards_to: ...}`, naming the class method that answers it, so a rename tool renames the two as one method.

Its report, `models`, lists each model with delegated class methods and their names.

## What it stands on

- Active Record's `_scoping(nil, registry) { instance_exec(...) || self }` in `lib/active_record/relation.rb`.
- The methods a relation answers a class method of its model with: a generated relation method (`GeneratedRelationMethods#generate_method`) or `ClassSpecificRelation#method_missing` in `lib/active_record/relation/delegation.rb`, each `scoping { model.method(...) }`, and `Relation#scoping` and `Relation#_scoping`, which give the block's value. So the copy on a relation or a collection proxy gives what the class method gives, with the model as `self`. The gem stands on this when it gives the copy the class method's result type (`Sigfactory.types_from_bodies`).
- `relation_class_methods_conformance.rb` runs in the bundle the conformances share, on a table of its own in memory. It checks that calling a model's public class method on a relation runs it scoped to that relation, that a relation and a collection proxy give what the class method gives with the model as `self`, and hands over the instance, private, and protected method names of `ActiveRecord::Relation` and `ActiveRecord::Associations::CollectionProxy`.
- The contract puts nothing on a sheet when the conformance did not run, ran on other files, or did not observe scoped class-method dispatch.

## Why it is right

These members are untyped skeletons for the model's own class methods, so there is no Lean model or certificate today. The conformance verifies scoped dispatch on a relation and supplies the reserved relation method names so relation methods keep their own signatures.

## What it assumes

- Ordinary Active Record relation scoping and class method forwarding.
- Public class methods declared in the model's own class body.

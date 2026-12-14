# Named scopes

`scope :name, -> { ... }` in a model, and in the `included do` block of a concern that one model alone includes.

## What it writes

- On the model's class, an overload of `self.scope` per scope it reads and a reader per scope; on the model's query (`_Query`), the reader of each plain scope.
- A plain scope is a block-less lambda with no parameters or only required positional ones. Rails runs its body on the model's relation, so the body is checked as returning the model's query, and the reader gives that query back, with an untyped value per parameter.
- A scope whose body is one `where` or `where.not` of the model's columns with nil, and whose block holds only methods that order by the model's columns, gives a narrowed query: `interface ::Model::_NameScope` keeps `where`, `order`, `limit`, and `includes` on the narrowed query and adds the block's methods, and `interface ::Model::_NameScopeWhereChain` keeps `not` on it. The block becomes `module ::Model::NameExtension : ::Model::_Query`, and its `do` line gets the note `# @implements ::Model::NameExtension`.
- A model with a scope that the contract does not read gets none of its scopes. So does a model whose extension block is on a line that cannot take the note.
- A scope in the `included do` block of a concern counts as a scope of the model when that model alone includes the concern, and no code mixes the concern in elsewhere (`PortableIncluders`). Its note, if it has an extension block, goes in the concern's file. A concern that several models include gives no scope here.

Its report, `rows`, lists each scope it read with its model, line, and file digest, and `scope`, the scope facts the model queries saw.

## What it stands on

The part `included`: the line of Active Support's `Concern#append_features` that runs the included block on the class that includes the concern. Without it the contract reads class bodies alone. `concerns_conformance.rb` of the concerns contract runs that line: it installs a concern whose included block makes a scope, and reads the scope on its hosts.

The rest is not its own. The scope facts, `scope` and `reserved_relation_methods`, are the model query stage's: that stage's marker lines and its conformance stand for them, and the contract reads them from the stage's report with the model rows (`query_types`, `order_columns`). It runs at the place `queried`, after the model queries and before `model_queries.rbs` is written.

## Why it is right

[NamedScopes.lean](NamedScopes.lean) models the relation a scope gives: the body's relation, or the original one for a nil body, with the extension attached. `certify` checks the written readers, `where`, `not`, and the block's methods against each row, holds the scope facts to what the conformance saw, and states for each scope that its relation is of the model, and for a scope with a block that the query keeps the block's methods.

The model has its own copy of the relation, `attach`, `ordinaryQuery`, and one lemma from [AssociationExtension.lean](../../../../lean/AssociationExtension.lean), because a folder model imports no file outside the folders. The copy goes when the association extensions move into a folder: this contract then says `certifies_with` that contract.

`examples` shows that a scope's ordering method keeps the narrowed query and that the plain query has no such method.

## What it assumes

- The scope facts are the model query stage's.
- A scope's lambda runs on the model's relation, and a nil body gives that relation back.
- The methods of an extension block are added to the relation the scope gives.

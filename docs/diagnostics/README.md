# Diagnose calls and fix application RBS

[sigfactory](../../README.md)

## What sigfactory rewrites

`sigfactory check` rewrites a diagnostic when Steep refused a call to one of the query methods (`where`, `find_by`, `order`, `pluck`, `includes`, `update!`, `create!`, and the others in `lib/sigfactory/registry.rb`) and the facts explain why:

```
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: ...)
app/services/checkout.rb:22:38: [error] LineItem.order_id takes Order::Id, Integer, or String, not Customer::Id.
```

The first names a column or an association the model does not have, with the closest name it does have. The second names a value of a type the column does not take. Every other diagnostic is printed as Steep wrote it. The receiver must be a model, its relation, or its association proxy as Steep types it: a call on an untyped value is not checked, and `sigfactory unchecked` lists each one.

## A read before the record is saved

A `NOT NULL` column, the primary key, and a `belongs_to` that the database holds to its record read as non-nil on a saved record, and as their type or `nil` on a record that may not be saved (see [Saved records](../rules/README.md#saved-records)). When Steep refuses a call on such a read because it can be `nil`, `sigfactory check` names the column or the association and says why the record may not be saved:

```
app/models/story.rb:12:41: [error] Story#title can be nil here. This validate block runs before the record is saved. nil has no method starts_with?.
app/models/story.rb:31:16: [error] Story#title can be nil here. check_title runs before the record is saved: a validate block calls it. nil has no method size.
app/models/story.rb:40:22: [error] Story#url can be nil here. tidy_url runs before the record is saved: it is a before_save callback. nil has no method strip.
app/models/story.rb:52:12: [error] Story#url can be nil here. The writer link= can run before the record is saved. nil has no method strip.
app/services/submit.rb:8:16: [error] Story#title can be nil on a record from Story.new until it is saved. nil has no method strip.
```

- "here" is code that Rails runs before the row is written. The second sentence names what Rails runs, which is a callback as the model writes it (`validate`, `before_save`), a writer, or `initialize`, and then the methods that lead from it to this code, where there are more than one: `label runs before the record is saved: the before_save callback tidy calls it through shorten.`
- A writer runs on a saved record too, so the sentence says that it can run before the record is saved.
- "a record from Story.new" is a record whose type says that it may not be saved, whether `new`, `build`, or `find_or_initialize_by` returned it or a block took it. The sentence does not say that the record is unsaved: the checker does not follow a save, so the same variable reads this way after `save!` too.
- Only a refused call on the read itself is rewritten. Where such a value is handed on, as an argument or through a variable, the diagnostic stays as Steep wrote it.
- `sigfactory assumed` writes the same read in a method that Rails does not run before the write with "if", since the read is `nil` only when the app calls that method on such a record: `Story#score can be nil if gone? runs before the record is saved. nil has no method <.` `check` does not report it.

To fix one, check for `nil` (`title&.strip`, `return if title.nil?`), or read the column from a record that a query returned. These diagnostics have the kind `unsaved_read`. Unlike the ones above, the baseline holds them, since code that an app already has can hold many.

## Where the app's own signatures are wrong

What the app's own signature files declare wins over what sigfactory writes, so Steep checks every caller against it, right or wrong. Steep compares a signature only with a `def` in the checked source, and only by its arity: it does not see visibility, `define_method`, `attr_*`, `module_function`, `private_class_method`, or what a library defines. sigfactory asks the booted app about each class, method, and constant those files declare, and `sigfactory check` prints each claim the app denies as an error with the id `Sigfactory::FalseSignature`, at the place the claim is written. In the example app, with the signature file and the code that `test/shop_test.rb` plants:

```
sig/stockroom.rbs:4:2: [error] The signature declares the constant Stockroom::AISLES, but the app does not define Stockroom::AISLES
sig/stockroom.rbs:5:2: [error] The signature declares Stockroom.open public, but the app's Stockroom.open is private
sig/stockroom.rbs:6:15: [error] The signature lets Stockroom#restock take (String sku), but the app's Stockroom#restock needs 2 positional arguments
sig/stockroom.rbs:13:2: [error] The signature declares Stocktake#tally public, but the app's Stocktake#tally is private
```

`private_class_method` made `Stockroom.open` private, `define_method` gave `Stockroom#restock` a block of two parameters, and `module_function` made `Stocktake#tally` a private instance method.

The files are the app's own signature files: `sig/**/*.rbs` outside `sig/sigfactory/`, so rbs-inline's `sig/generated/` too. sigfactory reports:

- a class or module the app does not define, once, where it is first declared, and nothing about what it holds;
- a class the app defines as a module, or a module it defines as a class;
- a superclass that is not the app's nearest named one: a signature cannot name an anonymous class, such as the one `Data.define` makes;
- a module the signature includes or prepends that is not among the ancestors of the class or module, and one it extends that is not among the ancestors of its singleton class;
- a constant that the class or module does not define, itself or through an ancestor below `Object`;
- a method the app does not have on that side, instance or singleton;
- a method the signature declares public that the app makes private or protected, and one it declares private that the app makes public;
- an overload that allows a call the method does not take: fewer positional arguments than it requires, more than it takes, a rest it does not have, a keyword it does not take, a required keyword left optional, or a keyword rest it does not have. Keywords passed to a method that takes none reach it as one more positional argument, and count as that. `new` is compared with `initialize`.

sigfactory says nothing where the app cannot say for sure:

- a method that `method_missing` could answer on that side, of the class or module or of an ancestor below `Object`;
- a method that a class or module below defines, such as an abstract method;
- an instance method of a module that nothing in the app includes, extends, or descends from: its methods can come from whatever includes it;
- private in the signature for a method the app makes protected: RBS has no protected;
- a class or module that raised while it loaded;
- a class or module that code the Steepfile checks and the autoloaders do not load defines, such as a test's: the app is booted without that code;
- a superclass or a mixin whose written name resolves to nothing declared, or to a class alias, and those of a file with a `use` directive, which changes what a name means there;
- the blocks a method takes, an overload written `(?)`, and a method that takes whatever it is given, such as a C method or one that forwards with `...`;
- a method the app has that no signature declares: sigfactory's skeleton writes it;
- what `sig/sigfactory/` declares.

The facts keep the answers under `answers`, by the names asked. A signature file that names something the facts were not asked about makes sigfactory read the app again, and `check --frozen` exits 2 and says where instead.

---

[Japanese](README.ja.md)

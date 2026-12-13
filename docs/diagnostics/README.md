# Diagnose calls and fix application RBS

[sigfactory](../../README.md)

## What sigfactory rewrites

`sigfactory check` rewrites a diagnostic when Steep refused a call to one of the query methods (`where`, `find_by`, `order`, `pluck`, `includes`, `update!`, `create!`, and the others in `lib/sigfactory/registry.rb`) and the facts explain why:

```
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: ...)
app/services/checkout.rb:22:38: [error] LineItem.order_id takes Order::Id, Integer, or String, not Customer::Id.
```

The first names a column or an association the model does not have, with the closest name it does have. The second names a value of a type the column does not take. Every other diagnostic is printed as Steep wrote it. The receiver must be a model, its relation, or its association proxy as Steep types it: a call on an untyped value is not checked, and `sigfactory unchecked` lists each one.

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

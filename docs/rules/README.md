# Type rules and limitations

[sigfactory](../../README.md)

## The rules

**Reads and writes.** An attribute has two types: what a read returns, and what an assignment or a query condition accepts. An enum reads its labels as strings and also takes them as symbols. A time reads as `ActiveSupport::TimeWithZone` and also takes a `Time`. A decimal reads as `BigDecimal` and also takes an `Integer`. A query condition also takes nil, an array, a Set, and a range of what the column takes.

**Saved records.** A reader assumes a record that was saved. The primary key reads as present, and a `NOT NULL` column reads as non-nil. A `belongs_to` reads as its record or nil, required or not: the foreign key can point at a row that is gone, a scope can hide the target, and assigning nil returns nil before the record is saved. `optional:` says whether that key may be null, not whether the reader can return nil.

**Custom types.** An attribute type class the app defines is untyped until `config/sigfactory.rb` declares its Ruby types. Give a class or an RBS type string, or an array of them. A block receives the type object, for a type class that serves many columns:

```ruby
# config/sigfactory.rb
Sigfactory.attribute_type "TypedId::Type" do |type|
  { reads: type.id_class, writes: [type.id_class, Integer, String] }
end
Sigfactory.attribute_type "Money::Type", reads: Money, writes: [Money, Integer]
```

The app still needs RBS for those classes themselves (here `TypedId` and `Money`), as for any class of its own.

**What stays untyped.** A type is exact or `untyped`, never close. `sigfactory untyped` lists each of these with its reason:

- a JSON or serialized column, which has no declared shape;
- an attribute type sigfactory does not know, such as a type of the app's own or of an adapter, until `config/sigfactory.rb` declares it;
- a model whose table does not exist: its class answers the query methods untyped, and a record answers no column;
- the target of `delegate_missing_to` that is not an association to one model: the model declares none of the methods it hands to it, so a call to one is an error until a signature file declares it;
- a scope whose name cannot end an RBS interface name: the relation it returns answers none of the methods of its block;
- the keys of a store and an Active Storage attachment, whose methods are written to take and return `untyped`;
- a polymorphic association, and an association whose model sigfactory does not read: an abstract class, a model with no table, or a gem's model that no signature the app reads declares;
- a composite primary key, or none;
- an enum whose model was loaded before sigfactory could read the enum's options, such as from an initializer;
- a column whose name RBS cannot spell as a keyword, such as `first name`: conditions and assignments leave it out;
- each parameter and each return of a method of the app's own classes, until one of the app's signature files declares it;
- a superclass, a module mixed in, or a self type that no signature the app reads declares: the skeleton is written without it;
- a protected method, which RBS cannot say: it is written public;
- a class, a method, or a constant whose name RBS cannot spell: it is left out;
- a method that a model's own files define over the one Rails generates: what the app wrote is what runs, so the method is written untyped, as in a skeleton, and not with Rails' type.

A method whose parameters come in an order RBS cannot write, such as a required one after an optional one, takes any positional arguments there, and one with a keyword RBS cannot spell takes any keywords.

The signatures also leave these untyped by design: the attributes of `build_x` and `create_x`, the arguments of a scope, a nested condition on an association or a table, raw SQL, the result of `group`, `sum`, and `average`, `pluck` of more than one column, and the values of an enum's mapping.

sigfactory reads the models the app's own files define: under `app/models`, and elsewhere under the root but `vendor/`, such as a model in `lib/` that extends a library's namespace. Such a model stands on its nearest superclass that sigfactory reads or a signature declares, such as `ActionText::Record`. It skips abstract classes, and a model whose table does not exist gets the query methods untyped. It also reads a library's model that a signature the app reads declares as a plain class, such as `ActiveStorage::Attachment`, and writes it the same signature, less what that signature declares, so its query methods and the columns the app adds to its table are found. A library signature that already gives the model its `ActiveRecord_Relation` types it, and sigfactory leaves that model to it.

---

[Japanese](README.ja.md)

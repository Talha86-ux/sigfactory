# Related work

The work that sigfactory's design takes an idea from, or answers the same question as, with the full reference of each.
A design note or a contract that leans on one of these says so and points here.

## An object that is not whole yet

A column that is NOT NULL gives a value on a record that the database holds.
On a record from `new` the same reader gives nil until the code sets it.
The checker sees one class for both records.

This is the question of non-null fields during construction, which object-oriented languages met first.

- Manuel Fähndrich and K. Rustan M. Leino. "Declaring and checking non-null types in an object-oriented language." OOPSLA 2003.
  A reference to an object under construction has a *raw* type: a read of a non-null field through it may give null.
  A method that can run on such an object is declared so, and is checked with a raw receiver.
- Alexander J. Summers and Peter Müller. "Freedom before commitment: a lightweight type system for object initialisation." OOPSLA 2011.
  Two states take the place of the raw types: an object is *free* while it is built and *committed* after, and a reference whose state is not known is *unclassified*.
  A read of a non-null field gives a value only through a committed reference.
  A method's receiver is committed unless the method says otherwise.

What sigfactory shares with them: the nil belongs to a state of the object, not to the field, so the field's type alone cannot be right for both states.

Where sigfactory differs:

- The object is a record of an ORM, and the state changes at a save or a load, not at the end of a constructor.
- The fact that a field has a value in the committed state is not declared by a person. It is read from the application: a NOT NULL column and a foreign key.
- No type is added to the language. The signatures stay plain RBS, and Steep or scarp checks them.

What the pipeline does is in [the saved world](../verification/contracts/README.md#the-saved-world).
It gives the two states two types, in plain RBS:

- The class of a model is the committed state: its readers are those of a saved record.
- An interface of the model holds the same readers with the nil, and the class together with that interface is the free state. `new` gives it.
- A method's receiver is committed unless the method can run before the row is written. Which methods can is not declared by a person either: it is read from the callbacks of the booted application and the calls on self from them.

The default is the one of Summers and Müller: a receiver is committed unless something says otherwise.
It is a premise here, not a checked fact: nothing stops code from calling a method that no callback reaches on a record from `new`.
The pipeline also keeps the count that shows what the premise buys: it checks the application with the nil in every reader too, and lists the errors that pass only by the premise.

A tool that generates signatures for Active Record meets the same choice for the one type it writes.

- Tapioca, the generator of RBI files for Sorbet, has the option `ActiveRecordColumnTypes` for its Active Record columns compiler: `persisted`, the default, writes a reader as the column's constraints give it for a saved record; `nilable` writes every reader with nil; `untyped` writes none.

sigfactory's class reads as `persisted` does. What it adds is the other state: the record from `new` and the code before the write keep the nil, so the errors that `persisted` cannot show are shown there.

## Types for Rails from a running application

- Brianna M. Ren and Jeffrey S. Foster. "Just-in-time static type checking for dynamic languages." PLDI 2016. (Hummingbird) <https://arxiv.org/abs/1604.03641>
  Type annotations are made while the application runs its metaprogramming, and each method body is checked statically when it is first called.
- Milod Kazerounian, Sankha Narayan Guria, Niki Vazou, Jeffrey S. Foster, and David Van Horn. "Type-level computations for Ruby libraries." PLDI 2019. (CompRDL) <https://arxiv.org/abs/1904.03521>
  A library method's type can compute from its receiver and arguments, so the keys of `where` are the columns of the table.

sigfactory answers the same need: the methods and the meanings that Rails makes at run time.
It reads the booted application once and then leaves the check to a plain static checker, with nothing running in the application.
The knowledge about a library method that those systems take from an annotation a person wrote, sigfactory holds as a contract that stands on the method's body in the locked gem, and a changed body stops the contract ([the research goals](goals.md)).

## Types from a sample of the outside world

- Tomas Petricek, Gustavo Guerra, and Don Syme. "Types from data: making structured data first-class citizens in F#." PLDI 2016. <https://arxiv.org/abs/1605.02941>
  A type is inferred from sample documents, with a proof of *relative type safety*: a typed program does not fail as long as its input has the shape of the samples.

sigfactory's promise has the same form.
A signature is right relative to its premises: the bodies of the library methods the contract read, and the facts of the booted application.
The premises are written down, and a run says which of them it saw hold.

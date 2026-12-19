- A model that a collection with `disable_joins: true` holds now gets untyped results from the queries of that collection and from its own class queries.
  Rails reads such a collection through a relation of another class, whose `limit` gives an array, and the model's class gives the same inside that collection's `scoping`, so the association relation those signatures named was not what Rails returned.
  The facts record `disable_joins` on each association (format 73), and `sigfactory untyped` lists the reason on the association.

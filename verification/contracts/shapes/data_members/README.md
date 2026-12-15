# Members of a Data class

A model constant with one binding can hold a new Data class. Ruby defines
each literal member as a reader and runs the block on the class. A note
on the opening line gives that class to the checker for the block alone.

Only plain methods without arguments are covered. A repeated name, a
computed member or a block that can change the class in other ways leaves
the constant alone. The values of the members and the methods stay untyped.
This assumes Ruby's Data is in scope and the class is not changed later.

Both new and [] take the members in order or by name. Methods defined
inside the block do not add constructor arguments.

# Rule blocks

What a Parslet parser calls inside a rule: `rule(:space) { match('\s').repeat(1) }`, `rule(:word) { letter.repeat(1) }`.

## What it writes

- `Parslet::ClassMethods#rule` gets `(untyped name, ?untyped opts) ?{ (instance) [self: instance] -> untyped } -> untyped`.
- The parser class calls `rule` as a method of its own (Parslet's parser extends `Parslet::ClassMethods`), so `instance` is that class's instance: a call in the block, such as `str`, `match`, or another rule, is checked as a call on the parser, and a name the parser does not answer is refused.
- The name, the label, and what the block gives stay untyped.

## What the gem ships

The type is the one the gem ships (`gives`).
It stands on three bodies of the locked Parslet:

- `Parslet::ClassMethods#rule` defines the method `name`, whose body wraps the block in `proc { self.instance_eval(&definition) }`, where self is the parser the method runs on, and builds `Atoms::Entity.new(name, opts[:label], &definition_closure)`.
- `Parslet::Atoms::Entity#initialize` keeps the block.
- `Parslet::Atoms::Entity#parslet` calls it once.

Parslet is not in the shop's lock, so the builder of the shipped file reads the member from the archive of each version the reviewed list names (`ruby verification/dependencies/reviewed_archives.rb DIR`).

## What it stands on

- The marker lines of `stands_on` in the locked Parslet.
- `rule_blocks_conformance.rb` runs on the archives: the locked Parslet is installed for a child Ruby. It builds a parser class with two rules and a subclass, parses with a parser, another parser of the class, and a parser of the subclass, and notes for each whether the block ran with self that parser, got the parser as its argument, and ran once over two parses. It also sees that the rule's method is the one `rule` defines in the locked file. The contract writes only when the gem gives the answers in `SEEN`.

## What it assumes

- No file of the application defines `rule` again on a parser class.
- No file of the application calls the block that `rule` keeps in another way.

The contract has no Lean model: the type it writes names no class, and the conformance sees self in each block.

# Core Ruby semantics and total Prism translation

A small first-order core language for Ruby with explicit `havoc` (`../lean/CoreRuby.lean`) and a total translator from `Prism::Node` to Core Ruby (`translator.rb`).

## Commands

- Compile the Lean model and verify axioms:
  `lean verification/lean/CoreRuby.lean`
- Run the translator and ivar checker tests:
  `bundle exec ruby verification/semantics/translator_test.rb`
- List all `Prism::Node` subclasses mapped conservatively to `havoc`:
  `bundle exec ruby verification/semantics/experiment.rb --havoc-nodes`
- Measure instance-variable retention on `test/fixture/shop`:
  `bundle exec ruby verification/semantics/experiment.rb --shop`
- Evaluate external counterexample case files (`CASES = [[id, expr, extra?], ...]`):
  `bundle exec ruby verification/semantics/experiment.rb --cases /path/to/cases.rb`

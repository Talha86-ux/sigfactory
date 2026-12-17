---
name: Lean contract for a Rails feature
about: Take an open cell of the feature table, or propose a new feature.
labels: lean-contract
---

<!-- verification/metrics/features/ lists each Rails feature. A feature with `lean: []` has no Lean model yet. -->

## Feature

- File in `verification/metrics/features/`:
- Calls:

## What the contract says

<!-- The types the calls take and return, and the cases where the type is not exact. -->

## How it is checked

- [ ] A Lean model with no `sorry` and no `axiom` in the contract folder (see `verification/contracts/README.md`)
- [ ] A certificate that checks the generated signature against the model
- [ ] A Ruby conformance that compares the model with CRuby and Rails
- [ ] Checked on a target application (CodeTriage, Writebook, Lobsters), and its name added to `checked_on`

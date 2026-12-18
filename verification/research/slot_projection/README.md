# Conditional slot projection

Run `lean Projection.lean` with Lean 4.36.0. This checks the theorems and
runs three synthetic regression checks. No app, gems or network are needed.
For an external ledger use `lean --run Projection.lean ledger.json`.

```json
{"available":["api-v1"],"groups":[
  {"key":"read","premises":["api-v1"],"requiresKeys":[],
   "slots":[{"key":"return","baseline":"untyped","proposed":"String"}]},
  {"key":"show","premises":["api-v1"],"requiresKeys":["read"],
   "slots":[{"key":"return","baseline":"untyped","proposed":"String"}]}
]}
```

The example selects two groups and adds two slots. Removing api-v1 selects
neither. Changing read's baseline to Integer also selects neither because
the proposed type conflicts and show requires read.

The producer supplies the complete inventory, unambiguous owner/side/method
keys, previously parsed type strings, premise IDs and dependency edges.
Each group must have a return slot. Use an empty proposal for a missing type.
Include a premise for every versioned input and remove its ID from available
on invalidation. A group with no premise is ineligible. Type strings compare
literally. The untyped substring filter is conservative.

The checker selects whole groups and repeatedly removes callers with missing
dependencies. Theorems cover preservation of existing slots, selection of all
slots together and withdrawal for absent premises or dependencies. Cycles
can survive when every recorded condition holds. This is a consistency check
on supplied evidence. It does not establish premise truth, dependency
completeness, Ruby semantics, RBS syntax or groundedness of recursive
derivations. The selected keys are for research only. No product types or
rename decisions are emitted.

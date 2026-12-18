# Conditional propagation experiments

These Ruby modules are standalone research code. They are not loaded by the
product. A successful derivation is conditional and grants no rename authority.
The checkers may agree on a wrong type. In particular, supplied call contracts
are premises, not proofs. Use matching source, boot and report revisions.
Discard dependent results and recompute when any premise changes.

Run from this directory with Ruby 3.4, Prism, RBS 4, Active Record 8.1 and
sqlite3. The lock test creates only an in-memory database.

```sh
set -e
for test in paired_flow private_flow parallel_inputs block_exit reader_maps yield_result lock_yield
do
  ruby "${test}_test.rb"
done
```

| Premise | Required conditions | Withdrawal check |
| --- | --- | --- |
| R2-PAIR | Closed private entry set, no external or reflective invocation, unchanged dispatch and locals, exact paired report spans. | paired_flow_test removes one report and removes seed sites, retracting the dependent chain. |
| R2-TUPLE | Normal fixed-width assignment with no splat or subsequent write. Preserve all union alternatives. | parallel_inputs_test rejects reassignment and splats. |
| R2-EXIT | Trust unique applicable contracts. No escaping break, early return, or unsupported block shape. | block_exit_test removes the contract and checks a break. private_flow_test removes an intermediate reader. |
| R2-ARRAY | Standard to_s and map on normal initialization. No array replacement. Never generalize mutable reader elements from initialization. | reader_maps_test mutates an exposed array after freezing its holder. |
| R2-YIELD | Standard File.open on a path, positional record consumer, no nonlocal exit. | yield_result_test changes the local and checks a missing block. |
| R2-LOCK | Recorded hosts and macro binding, standard transaction and with_lock. An absent parent can raise. Rollback can return nil. | lock_yield_test exercises false, rollback, nil receiver and changed forwarding. |

The paired test uses synthetic call reports and does not run a real checker.
No application code, external snapshots or hand-authored app signatures are
needed. The assertions check representative cases, not soundness in general.

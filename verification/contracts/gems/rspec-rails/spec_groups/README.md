# Rails spec groups

The contract names the module that RSpec Rails includes for each supported
type. Each module is a concern: a group that includes it includes first the
concerns it depends on, which the module's own ancestors do not show, so the
contract also stands on Active Support's include of a concern. It also lists the folders that can supply that type when the helper
enables file location inference. A type the group writes takes precedence.
The conformance asks the locked libraries to configure new groups and runs
no examples. The methods of each module keep their own declarations.

## What Lean proves

`SpecGroups.lean` models `metadata[:type] ||= type` and the ancestors a concern's include gives.

- `a_named_type_stays` and `the_folder_fills_a_missing_type`: for every app, a type the group names stays, and the folder supplies a missing one.
- `dependencies_come_after_the_module`: method lookup reaches the group module first, and each concern it depends on after it.
- `agrees_sound`: the checker that `certify` asks about one run holds the tables the conformance saw to the ones the contract types, and the type a group named in a folder of another type to the one it named.

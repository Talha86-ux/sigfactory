# Rails spec groups

The contract names the module that RSpec Rails includes for each supported
type. Each module is a concern: a group that includes it includes first the
concerns it depends on, which the module's own ancestors do not show, so the
contract also stands on Active Support's include of a concern. It also lists the folders that can supply that type when the helper
enables file location inference. A type the group writes takes precedence.
The conformance asks the locked libraries to configure new groups and runs
no examples. The methods of each module keep their own declarations.

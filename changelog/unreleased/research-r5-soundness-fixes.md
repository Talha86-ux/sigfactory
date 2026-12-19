- A test file that holds the example as a value, as `me = self`, `itself`, `let(:me) { self }`, or `method(:x).receiver` do, now leaves every let untyped, since any code may then stub the example through that value.
- A controller's `render` keeps its String type only where every template under the view paths of the app's controllers has Action View's own ERB, Builder, or Raw handler and its compiled Ruby holds no `return` and no write of the buffer; `render(inline:)` is untyped, since its text may end with `return`.
  The facts name the gate `plain_renders` in place of `plain_renderers`.

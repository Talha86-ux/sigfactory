# Controller results

What a controller's `redirect_to` and `head` give when they return: `redirect_to "/parcels"` gives `302`, and `head :ok` gives `true`.

## What the gem writes

- `ActionController::Instrumentation#redirect_to` returns `::Integer`. It answers ahead of the flash's and Redirecting's redirect_to in every controller, so the type is written there alone.
- `ActionController::Head#head` returns `true`.
- The parameters stay as the skeleton writes them. Only the result is typed.

## What it stands on

- `Redirecting#redirect_to` ends with `self.status = proposed_status`. An assignment gives the value assigned, whatever the writer does.
- `_extract_redirect_to_status` gives `302`, or what `ActionDispatch::Response.rack_status_code` gives for the status. That calls `Rack::Utils.status_code`, which gives the code of a symbol, raises for an unknown symbol, and calls `to_i` on any other value.
- `Flash#redirect_to` and `Instrumentation#redirect_to` give what `super` gave.
- `Head#head` ends with `true`.
- `controller_results_conformance.rb` calls each method on a controller of its own, with a path, a status symbol, a status code, and a flash key, and `head` with a code and a symbol.

## What it assumes

- No module of the app or a gem defines `redirect_to` or `head` ahead of Action Pack's in a controller. The gem withholds the type where the booted app shows one.
- No class or module of the app defines the private `_extract_redirect_to_status` ahead of Action Pack's. A controller that does, as one that returns the String `"302"`, gets that value from `redirect_to` and `redirect_back_or_to`, and the signatures do not show a private method. Both members name it in `calls:`, so the booted app is asked about it, and the gem withholds both types where anything answers it ahead. `redirect_back_or_to` names `redirect_to` too, which it calls on self. The conformance checks the override's result.
- A status that is not a Symbol gives an Integer from its `to_i`. Ruby's own classes do, but an object of the app's whose `to_i` gives another value makes `redirect_to` give that value. The shipped sentence above does not say this yet.

## What Lean proves

`ControllerResults.lean` models the chain for every application: Rack's tables, the rename of one symbol, where the status option sits, the statements that may raise before each method's end, and any number of forwarders around Action Pack's `redirect_to`.

- `redirect_gives_an_integer`: a redirect that returns gives an Integer, under the hypothesis that `to_i` gives an Integer for every value that reaches it.
- `a_to_i_of_its_own_breaks_it`: without that hypothesis the result can be another value, so the hypothesis cannot be dropped.
- `redirect_gives_what_it_assigned` and `forwards_give_the_inner_result`: the result is the status `redirect_to` assigned, through every forwarder.
- `head_gives_true`: a `head` that returns gives true.
- `agrees_sound`: the checker that `certify` asks about one run holds each observed redirect to the Integer status it set, each `head` to true, and the redirect with no status to 302.

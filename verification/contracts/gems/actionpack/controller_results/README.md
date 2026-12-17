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

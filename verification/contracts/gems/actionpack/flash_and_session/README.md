# Flash and session

What a controller reads and writes in the flash and the session of its request: `flash[:notice] = "Saved"`, `flash.now[:alert] = "Wrong"`, `session[:user_id] = user.id`, `session.delete(:user_id)`.

## What it writes

- A controller of `ActionController::Base` gets `flash`, which gives `ActionDispatch::Flash::FlashHash`, and `session`, which gives `ActionDispatch::Request::Session | Rack::Session::Abstract::SessionHash`. A controller of `ActionController::API` gets `session` alone: `API` does not include `ActionController::Flash`.
- Both session classes get the methods that each of them defines: `[]`, `[]=`, `delete`, `keys`, `key?`, `has_key?`, `include?`, `fetch`, `to_hash`, `to_h`, and `dig`. A key is a `String` or a `Symbol`, because each body converts it with `to_s`. `keys` gives `Array[String]`, and `to_hash` and `to_h` give `Hash[String, untyped]`.
- `FlashHash` gets `[]`, `[]=`, `now`, `empty?`, `key?`, `keys`, `delete`, `keep`, `discard`, `alert`, `notice`, and the writers of the last two. `now` gives a `FlashNow`, which gets `[]`, `[]=`, `alert=`, and `notice=`. `delete` gives the flash. `keep` and `discard` give the flash with no key and the value of a key.
- A value read from the flash or the session is `untyped`. It is whatever the code stored, after the session store's serializer. It is not `top`, because a call on a value read back would then be an error that says nothing true.

## Why a union for the session

The class of `session` depends on how the request was built. A session store in the middleware gives an `ActionDispatch::Request::Session`. With no store, the request gives the same class, disabled, and its writers raise. A controller test gives an `ActionController::TestSession`, which is a session hash of Rack. The type names both. It names the test's class by its superclass, `Rack::Session::Abstract::SessionHash`: `action_controller/test_case.rb`, which defines `TestSession`, loads only with a controller test, so the gem cannot name it in every app, and Rack's session file loads with Action Dispatch's.

## What the gem ships

The two types are the ones the gem ships (`gives`), for `ActionController::Base#flash` and `ActionController::Metal#session`, which `delegate` lines define, and for the same names of `ActionDispatch::TestProcess` and `ActionView::Helpers::ControllerHelper`. In a test, those two answer the names ahead of the controller's, so the controller's type stands only when they have the same types. Each stands on `Module#delegate` and `ActiveSupport::Delegation.generate`, which make a `delegate` line a method, and on the reader it calls: `ActionDispatch::Flash::RequestMethods#flash`, or `Rack::Request::Helpers#session` with `ActionDispatch::Request#default_session`.

## What it stands on

- The marker lines of `stands_on` in the locked Action Pack and rack-session: the bodies that convert each key with `to_s`, that load the stored hash with String keys, that build a `FlashHash` from the session, and the readers and writers of `FlashHash` and `FlashNow`.
- The parameter contract (`strong_parameters`) found the controllers and their ancestry. With no such ancestry the contract writes nothing.
- `flash_and_session_conformance.rb` runs on the booted application. On a session that a cookie store makes in a request, and on a `TestSession`, it writes and reads by a Symbol and a String, lists the keys, asks `key?` before and after `delete`, and calls `fetch` with a default, with a block, and with neither. On the flash of a request, it writes and reads, writes through `now`, lists the keys, and calls `delete`, `keep`, and `discard`. It sees that a controller's flash and session are its request's, and that a controller with no request has no session. The contract writes only when the gems give the answers in `SEEN`.

## What it assumes

- Standard Rails request dispatch: the controller runs inside a request. `request` is nil before dispatch sets it, so `flash` and `session` raise in a class body, in `initialize`, and on a controller made with `new`.
- No middleware and no code of the application replaces the session object with an object of another class.
- A test that includes `ActionDispatch::TestProcess` holds the request it drives in `@request`, and a view or a helper that reads `flash` or `session` renders for an Action Controller controller.

The contract has no Lean model: every type it writes is a class name, a union of the two session classes, whose methods the conformance calls, or `untyped`.

# GlobalID

Global ids of records: `record.to_gid_param`, `GlobalID.parse(text)`, and what a global id answers.

## What it writes

- `GlobalID.parse` takes a String or a GlobalID and gives a `GlobalID` or nil.
- `GlobalID#app`, `model_name`, `to_s`, and `to_param` give a String. `model_id` gives a String, or an Array of Strings for a key of more than one column.
- `GlobalID::Identification#to_global_id` and `to_gid` give a `GlobalID`, and `to_gid_param` gives a String. Each takes an optional Hash with `app:`.
- `ActiveRecord::Base` includes `GlobalID::Identification`.

Signed global ids, locators, and other options of the Hash stay out.

## What it stands on

- The marker lines of `stands_on` in the locked globalid (`parse`, `to_param`, the readers that a global id hands to its URI, the model id of one part or more, the railtie that includes the mixin, and the three methods of the mixin), in base64 (`urlsafe_encode64`), and in uri.
- `global_id_conformance.rb` runs on the archives: the locked globalid, base64, and uri are installed for a child Ruby, beside the Rails of the lock. It builds a made-up Rails application with two models in a database in memory, one with a plain key and one with a key of two columns. It makes a global id of each, parses it back, and notes the kind of value each typed method gave, and the URI and the parameter of three global ids.
- The contract writes nothing when the conformance did not run, when the Rails of the lock is not installed as a gem, or when other files were loaded than the ones it stands on. It stops the run when a method gave a kind of value that the signatures do not say.

## Why it is right

`GlobalId.lean` models the parameter of a global id: URL-safe Base64 of the URI with no padding. `encode_has_no_padding` proves that for every URI.
It has two checkers. `checkParameter` accepts a URI and a parameter only when the parameter is the model's encoding of the URI. `checkKinds` accepts a written return type only when it takes each kind of value that the run saw and no kind that the run did not see; `nil_must_be_written` and `unseen_kind_is_refused` show the two ways it refuses.

`certify` in `global_id.rb` hands `checkParameter` each URI and parameter that the conformance saw, and hands `checkKinds` the return type of each method as the signatures of the run hold it, beside the kinds the conformance saw.
`global_id_certificate_test.rb` shows that Lean refuses a parameter with padding, a `parse` that is written with no nil, and a `model_id` that is written as a String alone.

## What it assumes

- The application loads GlobalID's railtie, as Rails does, so every model includes the mixin.
- No file of the application defines these methods again.

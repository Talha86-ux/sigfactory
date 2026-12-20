# Attachments

`has_one_attached` and `has_many_attached` on a model: the reader each
macro makes, and `attached?` on the proxy it returns.

## What it writes

- `ActiveStorage::Attached::One` and `::Many`, with `attached?` as
  `() -> bool` and every other name the conformance saw the proxy
  answer, including those it answers through `method_missing`, untyped.
- For each model whose class body calls a macro with a literal name,
  and that does not define that reader itself, the reader as
  `() -> ::ActiveStorage::Attached::One` or `::Many`. A reader the
  model surface already declared untyped is rewritten.

It leaves out a name that is no literal, a reader the class body
defines, and a model the signatures do not declare. The writer, the
attachment associations, and `with_attached_*` stay untyped.

## What it stands on

- The marker lines of `stands_on` in the locked Active Storage: each
  macro defines a reader that keeps `Attached::One.new` or
  `Attached::Many.new` on the record; `One#attached?` is
  `attachment.present?`; `Many#attached?` is `attachments.any?`.
- `attachments_conformance.rb` builds a made-up Rails application
  around the locked gems, with variant processing disabled, calls the
  two macros on a model of its own, and reads the proxies before and
  after attach.

## Why it is right

`Attachments.lean` says the reader of each macro is that macro's
proxy and is never missing, and that `attached?` is presence for one
and any for many. `certify` hands Lean what the conformance saw, and
holds each written reader and each `attached?` to those types.
`attachments_certificate_test.rb` shows that Lean refuses a nil
reader, a filled attach that stayed empty, and a written reader that
still admits nil.

## What it assumes

- No application file defines the reader again on a model that calls
  the macro.
- `ActiveStorage::Attached::Model` is among the model's ancestors.
- The generated reader keeps the proxy in `@active_storage_attached`.

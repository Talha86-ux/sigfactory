# Mailer mail

What a mailer action does with its mail: `mail(to: user.email, subject: "Hi")` as the action's last line, `message.attachments`, `mail.subject`.

## What it writes

- A class of `ActionMailer::Base` gets `message`, which gives `Mail::Message`, and `mail`, which takes the headers and a block and gives `Mail::Message`.
- What the message holds is the Mail gem's to say. The contract types the message, not its headers or its body.
- `deliver_now` and `deliver_later` of the delivery stay out. `deliver_now` gives what `handle_exceptions` gives, which is the result of a `rescue_from` handler when one handles an error, `false` when a `before_deliver` callback halts, and `nil` for the `NullMail` of an action that never called `mail`. `deliver_later` gives what the configurable `delivery_job` gives from `perform_later`. No reviewed body settles every path of either, so both stay untyped.

## What the gem ships

The two types are the ones the gem ships (`gives`).

- `message` is Ruby's reader of `@_message`, which `attr_internal` makes. `ActionMailer::Base#initialize` writes `Mail.new` there, and `Mail.new` of the locked Mail gives `Message.new`. `process` writes a `NullMail` there after an action that never called `mail`, and `message=` writes what it is given. Both are public, so the type stays untyped where a file of the app's checked code calls a method named `process` or `message=`.
- `mail` gives `message` on each of its two ends, after it fills it, so it reads the message through the reader (`through:`) and stands on the reader's writers too.

## What it stands on

- The marker lines of `stands_on` in the locked Action Mailer and Mail: the writes of `@_message` in `initialize` and `process`, the two ends of `mail`, and `Mail.new`.
- `mailer_mail_conformance.rb` runs on the booted application. It makes a mailer of its own and runs an action that calls `mail` twice and one that never calls it, as `MessageDelivery` does with `process`. It sees that `mail` gives the message the mailer made, that a second call with no headers gives it again, that `message` inside an action is a `Mail::Message`, that `process` leaves a `NullMail` after an action that never called `mail`, and that `mail` is the method of the locked file and `message` Action Mailer's reader. The contract writes only when the gems give the classes in `SEEN`.

## What it assumes

- The app reads `mail` and `message` of a mailer inside its action, while `process` runs it. After an action that never called `mail`, `message` is a `NullMail`.
- No file of the app defines `mail` or `message` again on a mailer.

The contract has no Lean model: every type it writes is a class name, which the conformance sees.

## What Lean proves

`MailerMail.lean` models what a mailer does with `@_message`: initialize writes `Mail.new`, an action reads `message` and calls `mail`, which gives `message`, process writes a `NullMail` after an action that never called `mail`, and `message=` writes any value.

- `message_is_the_made_one`: every `mail` and `message` an action runs gives the `Mail::Message` that initialize made, provided the code calls neither `message=` nor `process` a second time. The contract names both as writers, so a call of either in the app takes the type away.
- `message_writer_breaks_it` and `a_second_process_breaks_it`: without that provision `message` gives another value, and `after_process_it_may_be_null`: a read after process ends is not covered, which the assumption on reads inside the action says.
- `agrees_sound`: the checker that `certify` asks about one run holds each class the conformance saw to the class of the made message.

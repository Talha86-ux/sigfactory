# Mailbox mail

What a mailbox reads of the email it processes: `mail.to`, `mail.in_reply_to`, `mail.body.to_s`, `inbound_email.message_id`.

## What it writes

- A class of `ActionMailbox::Base` gets `inbound_email`, which gives `ActionMailbox::InboundEmail`, and `mail`, which gives `Mail::Message`.
- What the message holds is the Mail gem's to say. The contract types the message, not its headers or its body.

## What the gem ships

The two types are the ones the gem ships (`gives`).

- `inbound_email` is Ruby’s reader of `@inbound_email`. Only `ActionMailbox::Base#initialize` sets it on a mailbox. The controller and the incinerator write on objects of their own, so a call to `show` leaves both types in place.
- `mail` is the line `delegate :mail, :delivered!, :bounced!, to: :inbound_email`. Its type stands on `Module#delegate` and `ActiveSupport::Delegation.generate`, which make the line a method, on `ActionMailbox::InboundEmail#mail`, which keeps what `Mail.from_source` gives for the source, on `Mail.from_source`, which is `Mail.new`, and on `Mail.new` of the locked Mail, which gives `Message.new`. It reads the inbound email through the reader (`through:`), so it stands on the reader's writers too.

## What it stands on

- The marker lines of `stands_on` in the locked Action Mailbox, Mail, and Active Support: the mailbox’s write of `@inbound_email`, the memoized parse in `InboundEmail#mail`, `Mail.from_source`, `Mail.new`, and the two methods that make a `delegate` line a method.
- `mailbox_mail_conformance.rb` runs on the archives: the locked Action Mailbox, Mail, and Active Support are installed for a child Ruby, beside the Rails of the lock. It builds a made-up Rails application with Active Storage and Action Mailbox, makes a mailbox of an inbound email whose source it gives, and notes the class of what `inbound_email`, `mail`, `InboundEmail#mail`, `Mail.from_source`, and `Mail.new` gave. It sees that the mailbox reads the email it was made with, that the mail is parsed once, that `Mail.from_source` parses any text, that `mail` takes no argument, and that `mail` is the method of the delegate line in the locked file. The contract writes only when the gems give the classes in `SEEN`.

## What it assumes

- Action Mailbox makes each mailbox, through its router or its test helper, with the inbound email it routes. A mailbox that the app makes with `new` holds whatever it was given.
- No file of the app writes `@mail` of an inbound email: the gem does not look for that write.
- No file of the app defines `mail` or `inbound_email` again on a mailbox or an inbound email.

## What Lean proves

`MailboxMail.lean` models a mailbox's `@inbound_email`, written by initialize, and the inbound email's `mail`, `@mail ||= Mail.from_source(source)`, which the mailbox's `mail` calls through its delegate line.

- `mail_is_a_message`: a mailbox made with an inbound email answers `inbound_email` with it, and every call of `mail`, the first and each one after, gives a `Mail::Message`, provided nothing else writes `@mail` of the inbound email.
- `a_write_of_mail_breaks_it` and `a_mailbox_of_another_value_breaks_it`: without that provision, or for a mailbox made with `new` on another value, the types do not hold, which the assumptions say.
- `agrees_sound`: the checker that `certify` asks about one run holds the classes the conformance saw to the model.

## The private database configuration

Rails resolves an adapter when it loads the record. This application
registers an adapter that raises if Rails tries to open a connection.
The mailbox needs only the source held by the record. The observation
therefore works even when the lock has no database driver.

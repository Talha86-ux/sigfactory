# railscan

railscan reads the models of a booted Rails app and writes RBS that names every column and every association.
With those signatures, plain Steep refuses a misspelled column, a misspelled association, a value of the wrong type, and the id of another table.
`railscan check` runs Steep and says each of those refusals in the model's own words.
railscan also writes a skeleton of every other class and module the app defines, exact in its shape and untyped in everything else, so the first check of an app with no signatures of its own reports calls that cannot work, not classes that are not declared.

## Quick start

Add railscan to the app's Gemfile:

```ruby
group :development do
  gem "railscan", require: false
end
```

After `bundle install`, `bundle exec railscan init` takes the app from nothing to its first check in one command: [Commands](#commands) lists what it writes. The steps below do the same by hand.

The signatures build on the Rails signatures of [gem_rbs_collection](https://github.com/ruby/gem_rbs_collection), so install those once with `bundle exec rbs collection init` and `bundle exec rbs collection install`. Then give Steep a target that reads `sig/railscan`:

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app"
end
```

Write the signatures. railscan boots the app in a child process, reads its models and its other classes and modules, and writes one file for each:

```
$ bundle exec railscan rbs
wrote sig/railscan/address.rbs
wrote sig/railscan/application_record.rbs
wrote sig/railscan/comment.rbs
wrote sig/railscan/coupon.rbs
wrote sig/railscan/customer.rbs
wrote sig/railscan/dimensions.rbs
wrote sig/railscan/gift_coupon.rbs
wrote sig/railscan/labelled.rbs
wrote sig/railscan/labelled/class_methods.rbs
wrote sig/railscan/line_item.rbs
wrote sig/railscan/order.rbs
wrote sig/railscan/parcel.rbs
wrote sig/railscan/payments.rbs
wrote sig/railscan/payments/card_charge.rbs
wrote sig/railscan/payments/declined.rbs
wrote sig/railscan/restock.rbs
wrote sig/railscan/shipping_quote.rbs
wrote sig/railscan/upcase_string.rbs
```

Check the app. A misspelled column in a query is an error, with the name the model does have:

```ruby
Order.where(customer: @customer, staus: %w[paid shipped])
```

```
$ bundle exec railscan check
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
1 diagnostic
```

The example app is in `test/fixture/shop`.

## Commands

Run each command from the app's root.

- `railscan init` takes an app from nothing to its first check. Each step does only what is missing, so a second run writes nothing, and it prints one line for each thing it wrote or found already there. It writes nothing in a directory with no `bin/rails`.
  1. With no `Steepfile`, it writes one with a single target that reads `sig` and checks whichever of `app` and `lib` the app has. A Steepfile that is there is never changed: when it reads no signature in `sig/railscan`, init prints the line to add.
  2. With no `rbs_collection.yaml`, it writes the one `rbs collection init` writes. When the collection is not installed, it runs `rbs collection install` in the bundle railscan runs in, which is the app's own when the app's Gemfile names railscan. When the install fails, it prints the install's output and what to run by hand, and goes on.
  3. With no `config/railscan.rb`, it writes one with a commented-out `Railscan.attribute_type` line for each attribute type railscan does not know, so the app fills in two classes and uncomments it.
  4. It writes the facts and the signatures, as `railscan rbs` does. When it wrote the Steepfile in step 1 and the app leans on a class of a standard library that RBS ships signatures for, such as `Net::HTTP`, it adds that library to the Steepfile, such as `library "net-http"`, and prints the line.
  5. With no `.railscan/baseline.json`, it writes one, as `railscan baseline` does, and prints the diagnostics railscan rewrote and the count. When there is one, it prints what `railscan check` would. When the collection is not installed or the Steepfile reads no signature in `sig/railscan`, it writes no baseline and says why.

  It ends with the files to commit, `.gem_rbs_collection/` for `.gitignore`, and the two commands that matter from there. It exits 1 when it could not write the baseline, and 0 otherwise.
- `railscan facts [--json]` boots the app, reads its models, and writes `.railscan/facts.json`. With `--json` it also prints them. When the app does not boot, it prints the app's own error and one line that says so, and exits 1.
- `railscan rbs` writes `sig/railscan/` from the facts and the app's own signature files. It reads the app again only when a file the facts depend on changed since they were written: `db/schema.rb` or `db/structure.sql`, a Ruby file the app's autoloaders load, `config/railscan.rb`, `config/application.rb`, or `Gemfile.lock`. A change to one of the app's own signature files, the Steepfile, or `rbs_collection.lock.yaml` changes what railscan writes but not what the app holds, so railscan writes again without booting the app, unless the signature file now names a class, a method, or a constant the facts were not asked about: only the booted app can say whether it has one. So does a change to a file the Steepfile checks that the autoloaders do not load, such as a test, which railscan reads from its source on every run. railscan owns `sig/railscan/`: it removes a file that no class gives any more, and a second run writes nothing. It reads the library signatures the Steepfile names, so it needs the Steepfile. It keeps what they declare in `.railscan/cache/`, keyed by the path and the content of each library signature file it reads, so it parses them again only when one of them changed, such as after a change to `rbs_collection.lock.yaml`. That folder has its own `.gitignore`, because the key names files by their place on one machine. When one of the app's signature files does not parse, it prints the file and the parser's message, exits 1, and writes nothing.
- `railscan check [--json] [--frozen] [--no-baseline] [PATH ...]` brings the facts and the signatures up to date, then type checks the app with its Steepfile, in process. It prints each error and warning as `path:line:column: [severity] message`, then the count on stderr. It exits 0 when it printed none and 1 otherwise. A path limits the check to those files.
  - When `.railscan/baseline.json` is there, it hides the diagnostics the baseline holds, and the count says how many it hid: `3 diagnostics (84 in the baseline)`. A diagnostic railscan rewrote is always printed. When a file has more of one diagnostic than the baseline holds, the last ones in the file are printed. When the baseline holds a diagnostic that no longer occurs, or occurs fewer times, it says how many and `run railscan baseline` on stderr, and does not fail. With a path, it judges the baseline for those files only: a run that did not check a file cannot know whether its entries still occur.
  - With a baseline, each call whose receiver Steep types as untyped is a warning too: ``path:line:column: [warning] Steep cannot check the call to `METHOD`: its receiver is untyped``, with the id `Railscan::UntypedCall`. Steep checks neither the method nor the arguments of such a call. The baseline holds how many of these each file has for each method, so new code cannot add one that nobody sees, and a call that becomes typed makes the baseline stale. These are all the calls Steep cannot check, as `steep stats` counts them; `railscan unchecked` lists only the query calls among them, and why.
  - Code that Steep did not check is an error with the id `Railscan::NotChecked` and the kind `not_checked`, whatever the Steepfile says, and it never goes on the baseline. Steep reports it as a hint or not at all, so a run looks clean where nothing was checked: a file that does not parse, a file Steep stopped on (one wrong `@type` annotation is enough), and a node Steep raised an error on.
  - What the app's own signature files claim and the booted app denies is an error with the id `Railscan::FalseSignature`, at the place the signature writes it: [Where the app's own signatures are wrong](#where-the-apps-own-signatures-are-wrong) says what is compared. It has no kind, so the baseline holds it as any diagnostic railscan did not rewrite, and a signature fixed since makes the baseline stale. A path of a signature file selects its findings.
  - `--no-baseline` prints every diagnostic, and leaves out the untyped calls: an app starts with hundreds.
  - `--json` prints one object per diagnostic it would print as text: `path`, `line`, `column`, `severity`, `id`, and `message`, and for a rewritten one also `model`, `kind` (`missing_column`, `missing_association`, or `wrong_type`), `name`, and `suggestion`. Code Steep did not check has `kind` `not_checked`.
  - `--frozen` is for CI. It never boots the app: it reads the committed `.railscan/facts.json` and `sig/railscan/`, and exits 2 with the name of the file when either is stale, including the name of an input that changed, such as one of the app's own signature files. It also exits 2 when one of the app's own signature files names a class, a method, or a constant the committed facts were not asked about, and says where: `railscan: sig/order.rbs:3 names Order#total, which .railscan/facts.json does not answer; run railscan rbs`. It also exits 2 when the baseline holds a diagnostic that no longer occurs, so a baseline only shrinks. Commit all three.
- `railscan baseline` runs the check and writes `.railscan/baseline.json`: each diagnostic railscan did not rewrite, and each untyped call, as its path, its id, its message, and how many times it occurs, with no line number, so an edit above a diagnostic does not take it off the baseline. It prints the diagnostics it leaves out, which are the ones railscan rewrote, and the count, as the next check will. A second run with nothing changed writes nothing. A baseline that an older railscan wrote (format 1, without the untyped calls) cannot be read: run `railscan baseline` again. When the Steepfile reads no signature in `sig/railscan`, it writes nothing and exits 2: the baseline would hold what railscan's signatures explain.
- `railscan unchecked [--json] [PATH ...]` lists the query calls railscan could not check, and why, as far as that can be said for sure. It reads each call to a query method that only Active Record answers (`where`, `find_by`, `pluck`, `order`, `includes`, and the others `lib/railscan/registry.rb` does not mark as common Ruby names) with at least one argument, in the files the Steepfile checks. A call is checked when Steep types its receiver as a model, its relation, or its association proxy. When Steep types the receiver untyped, the call is listed as `path:line:column: METHOD is not checked: RECEIVER is untyped`, followed by what the receiver is when the syntax and Steep say so: an instance variable whose class declares no type for it, a parameter of a method with no signature or with only railscan's skeleton, a local variable, or what a method returns. A call on a receiver of any other type is not a query on a model and is not listed. A chain of calls on an untyped receiver is followed back to where it starts. On stderr it prints how many it checks, such as `checked 10 of 12 query calls`, and it exits 0. `--json` prints one object per call: `path`, `line`, `column`, `method`, `receiver`, `kind`, `name`, and `owner`, and `calls` and `models`, described below, when there are any.

  When the chain starts at a parameter, a local variable, or an instance variable, it also says which models answer every method the code calls on that variable directly: within its method for a parameter or a local variable, and within the instance methods of its class in the same file for an instance variable, which in a test include the blocks of `test`, `setup`, and `teardown`. A model answers what its facts give it: its attributes and aliases and its associations, with the methods Rails defines for each, an enum's `x?` and `x!`, its accessors, and the public instance methods that it, its superclasses, and the modules they include define or that Rails generates for them. In the example app:

  ```
  test/support/receipt_printer.rb:6:64: where is not checked: customer.orders is untyped; customer is a parameter of ReceiptPrinter#heading, and railscan's skeleton leaves it untyped; Customer is the only model that answers email and orders
  test/support/receipt_printer.rb:8:38: where is not checked: order.line_items is untyped; order is a parameter of ReceiptPrinter#lines, and railscan's skeleton leaves it untyped; LineItem and Order answer line_items and total
  ```

  `LineItem` answers `total` because it hands what it does not answer to its order with `delegate_missing_to`. It says nothing more when no model or more than three answer, when the variable is assigned more than once, as a reassigned parameter is, or when the code calls a query on it that a record does not answer, such as `order`, which says it holds a class or a relation. A method that Active Record gives every model, such as `save`, is in no model's facts, so a call to one leaves nothing to say. A model that hands unknown methods to an object railscan cannot name, by `delegate_missing_to` to a polymorphic association or by a `method_missing` of its own, answers only what its facts give it. This is a statement about the models, not a type: the value can be anything else that answers the same names, and railscan writes no signature from it. To have the call checked, declare the type in the app's own signature files, such as `def heading: (Customer customer) -> String` in a file under `sig/`. `--json` gives the names as `calls` and the models as `models`.
- `railscan untyped [--json]` lists what railscan leaves untyped, why, and what the app can do about it, by the class or module each belongs to. `--json` prints one object per entry: `owner`, `subject`, `reason`, and `fix`.

## The app's own classes

Every class and module that the app's autoloaders load from inside the app's root gets a skeleton: its superclass, the modules it includes and extends, its constants, and each method its own files define, with the visibility and the parameters Ruby reports. Every parameter and every return is `untyped`, `initialize` returns `void`, and every method takes an optional block. A call with the wrong number of arguments, a keyword the method does not take, or a method the class does not have is an error. Nothing else is. An Action Cable channel also answers each identifier of the app's connection, such as `current_user` from `identified_by :current_user`, untyped, because Action Cable defines those methods on the channel only when a client subscribes.

```rbs
# sig/railscan/shipping_quote.rbs
class ::ShippingQuote
  RATES: untyped
  def carrier: () ?{ (?) -> untyped } -> untyped
  def initialize: (untyped parcel, ?untyped carrier, ?express: untyped) ?{ (?) -> untyped } -> void
  private def rate: (untyped zone) ?{ (?) -> untyped } -> untyped
  def self.cheapest: (untyped parcel, ?untyped carriers) ?{ (?) -> untyped } -> untyped
end
```

A `Data` class gets a reader for each member and both forms of `new` and `[]`, as its own `initialize` allows. A `Struct` class also gets a writer for each member, and the forms of `new` its `keyword_init` allows. A superclass that RBS knows only as generic, such as `KeyError`, takes `untyped` for each type parameter. A module that classes include gets, as its self type, the nearest class they all descend from, and a module that extends `ActiveSupport::Concern` runs its `included` block with that class as self, and its `prepended` block too when a class prepends it. A class that prepends a module says so with `prepend`. A module that one model alone includes also gets `<Model>::_Record`, the interface that holds the model's columns, associations, and the rest of its record methods, with the public methods the model and its other modules define that railscan writes untyped, so a concern can call them, and its `included` block runs with the model itself as self, so a scope there calls the model's query methods; its other methods run with the model as self, so they can call the model's private methods too. A module that several models alone include gets `<Module>::_Shared`, the record methods every one of those models writes alike, such as an association they all have, and its `self.class` answers its class methods too. A module that the app mixes into one library class, as `ActiveSupport.on_load(:active_record) { include M }`, `ActiveStorage::Attachment.include M`, or a `prepend` does, runs its methods and its `included` block on that class. A module that the app mixes into several library classes and that only the source defines, such as one an initializer includes into Active Storage's controllers, gets as its self type the nearest class they all descend from. A method the app's own files define on a library class, as in `ActiveSupport.on_load(:active_storage_blob) do def accessible_to?(user)`, is declared on that class, untyped, unless a signature declares it. So is a public method that a library defines on its own class, such as `set` that Active Support defines on `ActiveSupport::CurrentAttributes`, when no signature declares it on the class, on a module or an interface the signature includes or extends, or on any of the class's ancestors; a method written in C, one of a standard library, and `new` are left to RBS. `railscan untyped` names each class and how many methods it got. A helper module that Rails mixes into views gets `ActionView::Base` and the route helpers. It also gets, as an interface `<Helper>::_View` in its self type, the public methods of the app's other helper modules, of the helper modules a gem adds that no signature declares (such as `turbo_frame_tag`), and the `helper_method` methods that every view it is mixed into has, so one helper can call another. The views are those of the app's own controllers and mailers: Rails mixes the app's helpers into a gem's controllers too, whose templates call none of them. A namespace that is only a directory is a module. When the app opens a gem's namespace, as with a `lib/active_search/` directory of its own, the namespace keeps the gem's methods, and the gem's classes and modules in it are the gem's: each is read from outside, with its methods, unless the app's files define a method in it.

The app's own code is what the autoloaders load from directories inside the app's root, except `vendor/` and the directories gems are installed in. Every autoloaded file is an input of the facts. Tests, initializers, and files the app requires by hand are not autoloaded, so the booted app does not show them to railscan.

**Classes and modules of a gem with no signature.** When the app's code descends from, includes, or extends a class or module that no signature the app reads declares, such as a gem's that the RBS collection has no signatures for, railscan writes a skeleton of it too, from the booted app: the methods it defines, with the parameters Ruby reports, and its superclass and mixins where a signature knows them. It does the same for the classes and modules that hold it, so the name resolves, and for one the code names directly, such as `Resque.enqueue` or `rescue SQLite3::Exception`: railscan reads every constant the checked files name that nothing it reads defines, and asks the booted app what each means where it is written, as Ruby looks it up. `railscan untyped` lists each one, with the gem it comes from. A class of a standard library that RBS ships signatures for, such as `Net::HTTP`, gets no skeleton: `railscan untyped` says to add `library "net-http"` to the Steepfile instead. A checked file that names a constant the app was not asked about, such as a test that starts to use a gem, makes railscan read the app again. railscan reads these only once the RBS collection is installed, because before that it cannot tell which classes have a signature.

**Tests and other code the autoloaders do not load.** A Ruby file the Steepfile checks that the autoloaders do not load, such as a test, gets a skeleton too, read from its source. So does a file that the autoloaders ignore inside a directory they load, such as `lib/ext` under `autoload_lib(ignore: %w[ext])`. railscan reads it with Prism on every run and the facts do not keep it, so a changed test needs no new read of the app. To type check the tests, add `test` to the check line:

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app", "test"
end
```

`railscan init` writes `check "app", "lib"` and leaves `test` to the app.

The source gives each class and module what the text settles: its superclass and the modules it includes and extends, each name resolved through the classes and modules it is written in, innermost first, as Ruby looks up a constant; its constants; and each method it defines with `def`, `attr_reader`, `attr_writer`, `attr_accessor`, `alias`, `alias_method`, or Active Support's `delegate`, with its visibility and the parameters Ruby would report. A method from `delegate` is public unless `private: true` says otherwise, whatever visibility is around it, as Active Support defines it. A class, a module, or a constant in the block of `ActiveSupport.on_load`, `Rails.application.config.to_prepare`, `Rails.application.reloader.to_prepare`, or `after_initialize` is read as if written around the block, because Rails runs the block once the framework loads or the app is prepared, and a block defines a constant where it is written; the methods and macros in that block run on the framework's class and are not read. A `Struct.new` or `Data.define` with literal members is a record, as in `app/`. A class the autoloaders also load keeps the shape Ruby reported for it and gains only the methods and constants the source alone defines. A method that two files define in two ways takes any arguments and is public, because which file loads last is not in the text. What the text does not settle is not written: a method from `define_method`, a `def` inside a block or a condition, a class inside any other block, a class written with its namespace, such as `class Admin::Report`, inside another class or module, and `prepend`. Each name the checked code calls on `tag`, such as `tag.lexxy_prompt`, becomes an untyped method of Action View's tag builder, which answers any name with an element of that name, unless a signature declares it.

Rails runs the blocks of `test`, `setup`, and `teardown` with the test as self. The Rails signatures give those blocks no self, so Steep would read every assertion in them as a call on the class. When the app's code reopens or subclasses `ActiveSupport::TestCase`, railscan says so in `sig/railscan/active_support/test_case.rbs`. In the example app, `test/test_helper.rb` adds the helper `regular`:

```rbs
class ::ActiveSupport::TestCase
  def self.test: (untyped name) ?{ () [self: instance] -> untyped } -> untyped
  def self.setup: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
  def self.teardown: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
  def regular: (?untyped name) ?{ (?) -> untyped } -> untyped
end
```

A block method that one of the app's signature files declares is left to that file. The example app's `test/` checks with no diagnostic, and a misspelled column in a test is named as in `app/`:

```
test/models/order_test.rb:16:29: [error] Order has no column stauts. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
```

**What stays noisy in tests.** A call to a helper that no signature the app reads declares is a missing method: a system test's `visit` or `assert_text` when the collection holds no signatures for the library behind them. A test whose superclass is `ActionDispatch::IntegrationTest` or `ActionDispatch::SystemTestCase` answers the route helpers, as Rails makes it. A test class whose superclass no signature declares is written without it, so its blocks run with the class as self. `railscan baseline` holds these, so a check prints only what is new.

**What the app declares wins.** The app's own signature files are the `.rbs` files under `sig/` outside `sig/railscan/`, so the files rbs-inline writes to `sig/generated/` are among them. railscan leaves out whatever they declare: a method, an attribute, an alias, a constant, and a superclass. That holds for a model's methods too. Three lines of rbs-inline give one method a real type:

```ruby
# app/services/payments/card_charge.rb
# rbs_inline: enabled

  #: () -> Money
  def amount = @order.total
```

After `bundle exec rbs-inline --output=sig/generated app`:

```
$ bundle exec railscan rbs
removed sig/railscan/payments/card_charge.rbs
```

rbs-inline declares every method of a file it is enabled in, untyped where the file says no type, so railscan's skeleton of that class had nothing left to say. A signature file written by hand can declare one method alone: `test/fixture/shop/sig/shipping_quote.rbs` declares `ShippingQuote#price`, and the skeleton above leaves out that method and keeps the rest. A class the app's files declare whole gets no file from railscan. Steep reads only what the Steepfile names, so give it `signature "sig"`.

railscan writes one file per class or module, at the path of its name: `Payments::CardCharge` is `sig/railscan/payments/card_charge.rbs`, and a model's skeleton is part of the model's file. A change to one class is then a change to one file, and the file of a class that is gone is removed with it.

**Methods defined in a block.** Steep counts a method defined in a block as a method of the class around the block, but Ruby defines it on the class or module the block runs on. railscan tells the checker which one, with a comment it adds at the end of the line the block opens on, in the text it hands the checker and never in the app's file, so no line and no column moves. `X = Data.define(...) do`, `Struct.new`, `Class.new`, and `Module.new` get `# @implements ::X`. A concern's `class_methods do` gets `# @implements ::Concern::ClassMethods`, and each method in it gets `# @type self: singleton(::Model)` on its `def` line, where the model is the one that includes the concern, or the concern's self type: the methods run on that class. A concern's own `module ClassMethods` needs no `@implements`, and its methods get the same `@type self`. A block of `ActiveSupport.on_load(:active_storage_blob) do` gets `# @implements ::ActiveStorage::Blob`, the class Rails ran it on, when it defines methods, and `# @type self: singleton(::ActiveStorage::Blob)` when it does not. The block of `has_many :items do`, in the model or in a concern's `included do`, gets `# @implements ::Model::ItemsAssociationExtension`, the module Active Record makes of it, and each method in it gets `# @type self: ::Item::ActiveRecord_Associations_CollectionProxy & ::Model::ItemsAssociationExtension`, the proxy that extends the module, when every association that extends it holds one model. The block of a callback that Rails runs on an instance, such as `before_action do`, `before_save do`, `rescue_from KeyError do`, or `content_security_policy do |policy|`, in a class body or in a concern's `included do`, gets `# @type self: ::Klass`, or for a concern the one class that includes it, or else its self type with the concern, as `::ApplicationController & ::Concern`, so the block reaches the concern's private methods. railscan leaves a block as it is when no signature declares the name, when the line already ends with a comment, or when a method of `class_methods` or of an association is an endless `def`, which has no line of its own to say its self on. Steep reads the text railscan hands it; scarp reads files, so railscan runs it in a temporary folder that links to the app's files and holds the changed ones.

**Lambdas of controller macros.** Rails runs the `by:` and `with:` lambdas of `rate_limit`, the `if:` and `unless:` lambdas of `protect_from_forgery`, `content_security_policy`, and `allow_browser`, the `block:` lambda of `allow_browser`, and the block of `etag`, on the controller that takes the request, but the Rails signatures take them untyped, which leaves a lambda's self the class. railscan gives each controller its own `rate_limit`, `protect_from_forgery`, `content_security_policy`, `allow_browser`, and `etag`, whose lambdas and blocks take that controller as self, so `with: -> { redirect_to root_path }` is checked on the controller. A Symbol in their place is its own overload. A concern that one controller alone includes, such as one of `ApplicationController`, runs its `included` block and its methods on that controller, so such a lambda there reaches the controller's private methods and the concern's.

**Private constants.** A constant made private with `private_constant` is written as a plain constant, because RBS has no private constant. Ruby does not list one to the booted app, so railscan reads it from the file that defines it. Code in its own class can then use it, and Steep also lets code outside read it, which Ruby refuses.

**The default of a belongs_to.** Rails runs the lambda of `belongs_to :account, default: -> { board.account }` on the record. railscan gives the model's `belongs_to` an overload for that association whose `default:` lambda takes the model as self, so `board` is checked on the record.

**What Steep cannot follow.** Some Ruby that the skeletons describe exactly still draws a diagnostic, because Steep reads it another way. Steep counts a method defined in a block that railscan does not mark, such as one in the block of a scope, or an endless `def` in `class_methods do ... end` or in the block of an association, as a method of the class around the block. It types a lambda in a class body, such as a scope's body or `rescue_from ..., with: -> { ... }`, with the class as self. It refuses a splat, such as `new(*values)` or `new(**hash)`, into required parameters. The example app shows three of these. The last two lines come from the block of a scope in `Order`:

```
app/models/concerns/labelled.rb:8:30: [error] Type `singleton(::ApplicationRecord)` does not have method `order`
app/models/concerns/labelled.rb:12:8: [warning] Method `::Labelled#label_prefix` is not declared in RBS
app/models/order.rb:21:8: [warning] Method `::Order#newest_first` is not declared in RBS
app/models/order.rb:21:23: [error] Type `::Order` does not have method `order`
```

## What railscan does with each feature

Each row is one family of Rails features: what railscan writes for it, and what stays untyped. Exact means that Steep refuses a wrong call and accepts a correct one.

| Feature | What railscan writes | Exact or untyped |
|---|---|---|
| Columns | a reader, a writer, `x?`, and the dirty-tracking methods of each column | exact. A JSON or serialized column, or a type railscan does not know, is untyped until `config/railscan.rb` declares it |
| Attributes with no column (`attribute`) | the same methods, and a keyword of `new`, `update`, and `assign_attributes` | exact. No query condition takes one |
| `alias_attribute` | the column's methods under the alias, and the alias in every condition, assignment, and column literal | exact |
| Query conditions (`where`, `find_by`, `exists?`, `rewhere`, `destroy_by`, `where.not`) | a keyword for each column and alias, with the types it takes | exact. Raw SQL, a nested condition, and a string key are untyped |
| Column names (`order`, `pluck`, `pick`, `select`, `group`, `calculate`, `maximum`) | a symbol for each column and alias | exact. A string is not checked |
| Writes past the writers (`update_columns`, `update_column`, `increment!`, `toggle!`) | a keyword or a symbol for each column. `increment` and `toggle` take any attribute | exact for columns. In the unreleased version, `update_column` and `update_columns` also accept `touch:` on Rails 8.1 and later. Its value is `untyped` |
| `in_batches` (unreleased) | on a model, relation or association proxy | without a block, returns a `BatchEnumerator`. With a block, yields a relation of the model for each batch |
| Associations | the reader, the writer, `build_x`, `create_x`, `x_ids`, and a symbol in `includes`, `joins`, `where.missing`, and `where.associated` | exact. A polymorphic association is untyped |
| Association extensions (`extend:` or a block) | the reader returns the proxy together with the modules | exact on the reader. A relation chained from it, such as by `where`, does not answer them, so Steep refuses that call |
| Enums | the predicates, the bang methods, the scopes, and the labels as the column's values | exact |
| Scopes | a class method of the model, its relation, and its proxy, and the methods of a scope's block through the interface `_Scope_<name>` | the arguments are untyped. A relation chained from the scope does not answer the block's methods, so Steep refuses that call |
| Methods Rails generates (`has_secure_password`, `has_secure_token`, `accepts_nested_attributes_for`, `delegated_type`, store accessors, attachments, and class methods such as `thread_mattr_accessor`'s) | each method with the parameters Ruby reports | the returns are untyped |
| `delegate_missing_to` | for an association to one model, each public method of that model that the record does not answer itself | the returns are untyped. Any other target declares nothing, and `railscan untyped` lists it |
| A model's class methods on a relation or a proxy | each public class method that the app's files give the model, and each one Rails defines for this model alone, such as `find_by_password_reset_token` for `has_secure_password` | untyped |
| A model with no table | the query methods | untyped, and `railscan untyped` lists it |
| Route helpers | each `_path` and `_url` helper, where Rails includes them and in a module that every class including it has them in, on `Rails.application.routes.url_helpers` itself, and in an integration test and a system test; `main_app` wherever Rails includes it, an engine's controller too, which answers the same helpers; `polymorphic_url` and `polymorphic_path`, with their `edit_` and `new_` forms, beside the `_url` helpers | the returns are `String`, the arguments untyped |
| A module a gem mixes into a Rails class the app stands on, such as `ActionController::Base` | the include or extend on that class, and the module's skeleton when no signature declares it | the module's methods untyped |
| Options set on `Rails.application.config`, such as `config.app_version = ...` | a reader and a writer of each on `Rails::Application::Configuration`, where the Rails signatures declare neither | untyped |
| Mailers | each action as a class method, and after `with` | the returns are the delivery together with `Mail::Message`, the arguments untyped |
| `CurrentAttributes` | each public instance method as a class method | untyped |
| The app's other classes and modules | a skeleton: the superclass, the mixins, the constants, and each method with its parameters | the shape is exact, every type untyped |
| `record[:name]` and `read_attribute` | nothing beyond the Rails signatures | untyped: a record loaded with a custom `select` answers names the schema does not have |
| Code the Steepfile checks and the autoloaders do not load, such as tests | a skeleton read from the source, and the blocks of `test`, `setup`, and `teardown` with the test as self | the shape is exact where the source settles it, every type untyped |
| Initializers, and files the app requires by hand that the Steepfile does not check | nothing | not read |

## What railscan rewrites

`railscan check` rewrites a diagnostic when Steep refused a call to one of the query methods (`where`, `find_by`, `order`, `pluck`, `includes`, `update!`, `create!`, and the others in `lib/railscan/registry.rb`) and the facts explain why:

```
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: ...)
app/services/checkout.rb:22:38: [error] LineItem.order_id takes Order::Id, Integer, or String, not Customer::Id.
```

The first names a column or an association the model does not have, with the closest name it does have. The second names a value of a type the column does not take. Every other diagnostic is printed as Steep wrote it. The receiver must be a model, its relation, or its association proxy as Steep types it: a call on an untyped value is not checked, and `railscan unchecked` lists each one.

## Where the app's own signatures are wrong

What the app's own signature files declare wins over what railscan writes, so Steep checks every caller against it, right or wrong. Steep compares a signature only with a `def` in the checked source, and only by its arity: it does not see visibility, `define_method`, `attr_*`, `module_function`, `private_class_method`, or what a library defines. railscan asks the booted app about each class, method, and constant those files declare, and `railscan check` prints each claim the app denies as an error with the id `Railscan::FalseSignature`, at the place the claim is written. In the example app, with the signature file and the code that `test/shop_test.rb` plants:

```
sig/stockroom.rbs:4:2: [error] The signature declares the constant Stockroom::AISLES, but the app does not define Stockroom::AISLES
sig/stockroom.rbs:5:2: [error] The signature declares Stockroom.open public, but the app's Stockroom.open is private
sig/stockroom.rbs:6:15: [error] The signature lets Stockroom#restock take (String sku), but the app's Stockroom#restock needs 2 positional arguments
sig/stockroom.rbs:13:2: [error] The signature declares Stocktake#tally public, but the app's Stocktake#tally is private
```

`private_class_method` made `Stockroom.open` private, `define_method` gave `Stockroom#restock` a block of two parameters, and `module_function` made `Stocktake#tally` a private instance method.

The files are the app's own signature files: `sig/**/*.rbs` outside `sig/railscan/`, so rbs-inline's `sig/generated/` too. railscan reports:

- a class or module the app does not define, once, where it is first declared, and nothing about what it holds;
- a class the app defines as a module, or a module it defines as a class;
- a superclass that is not the app's nearest named one: a signature cannot name an anonymous class, such as the one `Data.define` makes;
- a module the signature includes or prepends that is not among the ancestors of the class or module, and one it extends that is not among the ancestors of its singleton class;
- a constant that the class or module does not define, itself or through an ancestor below `Object`;
- a method the app does not have on that side, instance or singleton;
- a method the signature declares public that the app makes private or protected, and one it declares private that the app makes public;
- an overload that allows a call the method does not take: fewer positional arguments than it requires, more than it takes, a rest it does not have, a keyword it does not take, a required keyword left optional, or a keyword rest it does not have. Keywords passed to a method that takes none reach it as one more positional argument, and count as that. `new` is compared with `initialize`.

railscan says nothing where the app cannot say for sure:

- a method that `method_missing` could answer on that side, of the class or module or of an ancestor below `Object`;
- a method that a class or module below defines, such as an abstract method;
- an instance method of a module that nothing in the app includes, extends, or descends from: its methods can come from whatever includes it;
- private in the signature for a method the app makes protected: RBS has no protected;
- a class or module that raised while it loaded;
- a class or module that code the Steepfile checks and the autoloaders do not load defines, such as a test's: the app is booted without that code;
- a superclass or a mixin whose written name resolves to nothing declared, or to a class alias, and those of a file with a `use` directive, which changes what a name means there;
- the blocks a method takes, an overload written `(?)`, and a method that takes whatever it is given, such as a C method or one that forwards with `...`;
- a method the app has that no signature declares: railscan's skeleton writes it;
- what `sig/railscan/` declares.

The facts keep the answers under `answers`, by the names asked. A signature file that names something the facts were not asked about makes railscan read the app again, and `check --frozen` exits 2 and says where instead.

## The rules

**Reads and writes.** An attribute has two types: what a read returns, and what an assignment or a query condition accepts. An enum reads its labels as strings and also takes them as symbols. A time reads as `ActiveSupport::TimeWithZone` and also takes a `Time`. A decimal reads as `BigDecimal` and also takes an `Integer`. A query condition also takes nil, an array, a Set, and a range of what the column takes.

**Saved records.** A reader assumes a record that was saved. The primary key reads as present, a `NOT NULL` column reads as non-nil, and a required `belongs_to` reads as its record, not nil.

**Custom types.** An attribute type class the app defines is untyped until `config/railscan.rb` declares its Ruby types. Give a class or an RBS type string, or an array of them. A block receives the type object, for a type class that serves many columns:

```ruby
# config/railscan.rb
Railscan.attribute_type "TypedId::Type" do |type|
  { reads: type.id_class, writes: [type.id_class, Integer, String] }
end
Railscan.attribute_type "Money::Type", reads: Money, writes: [Money, Integer]
```

The app still needs RBS for those classes themselves (here `TypedId` and `Money`), as for any class of its own.

**What stays untyped.** A type is exact or `untyped`, never close. `railscan untyped` lists each of these with its reason:

- a JSON or serialized column, which has no declared shape;
- an attribute type railscan does not know, such as a type of the app's own or of an adapter, until `config/railscan.rb` declares it;
- a model whose table does not exist: its class answers the query methods untyped, and a record answers no column;
- the target of `delegate_missing_to` that is not an association to one model: the model declares none of the methods it hands to it, so a call to one is an error until a signature file declares it;
- a scope whose name cannot end an RBS interface name: the relation it returns answers none of the methods of its block;
- the keys of a store and an Active Storage attachment, whose methods are written to take and return `untyped`;
- a polymorphic association, and an association whose model railscan does not read: an abstract class, a model with no table, or a gem's model that no signature the app reads declares;
- a composite primary key, or none;
- an enum whose model was loaded before railscan could read the enum's options, such as from an initializer;
- a column whose name RBS cannot spell as a keyword, such as `first name`: conditions and assignments leave it out;
- each parameter and each return of a method of the app's own classes, until one of the app's signature files declares it;
- a superclass, a module mixed in, or a self type that no signature the app reads declares: the skeleton is written without it;
- a protected method, which RBS cannot say: it is written public;
- a class, a method, or a constant whose name RBS cannot spell: it is left out;
- a method that a model's own files define over the one Rails generates: what the app wrote is what runs, so the method is written untyped, as in a skeleton, and not with Rails' type.

A method whose parameters come in an order RBS cannot write, such as a required one after an optional one, takes any positional arguments there, and one with a keyword RBS cannot spell takes any keywords.

The signatures also leave these untyped by design: the attributes of `build_x` and `create_x`, the arguments of a scope, a nested condition on an association or a table, raw SQL, the result of `group`, `sum`, and `average`, `pluck` of more than one column, and the values of an enum's mapping.

railscan reads the models the app's own files define: under `app/models`, and elsewhere under the root but `vendor/`, such as a model in `lib/` that extends a library's namespace. Such a model stands on its nearest superclass that railscan reads or a signature declares, such as `ActionText::Record`. It skips abstract classes, and a model whose table does not exist gets the query methods untyped. It also reads a library's model that a signature the app reads declares as a plain class, such as `ActiveStorage::Attachment`, and writes it the same signature, less what that signature declares, so its query methods and the columns the app adds to its table are found. A library signature that already gives the model its `ActiveRecord_Relation` types it, and railscan leaves that model to it.

## Checking with scarp

[scarp](https://rubygems.org/gems/scarp) is a type checker written in Rust that reports what Steep 2.1 reports. When the scarp gem is in the bundle and has a binary for the platform, `railscan check`, `railscan baseline`, `railscan unchecked`, and `railscan init` type check with it, and print what they print with Steep. A check of the example app took 8.3 s with Steep and 1.2 s with scarp. Add the gem beside railscan:

```ruby
group :development do
  gem "railscan", require: false
  gem "scarp", require: false
end
```

scarp has a binary for macOS on Apple silicon and for Linux with glibc. On any other platform, and without the gem, railscan checks with Steep, which stays its dependency. `RAILSCAN_CHECKER=steep` checks with Steep whatever is installed, and `RAILSCAN_CHECKER=scarp` stops when scarp cannot run. scarp calls itself an experiment: where the two differ, Steep is right.

## How it works

`railscan facts` runs `lib/railscan/reflect.rb` inside the app through `bin/rails runner`, with the app's own bundle. Everything else reads the JSON it writes and never boots the app. `lib/railscan/declarations.rb` reads what the app's own signature files and the library signatures declare, `lib/railscan/outline.rb` reads the classes and modules of the checked code the autoloaders do not load from its source, `lib/railscan/signatures.rb` turns facts, those declarations, and those outlines into RBS, `lib/railscan/project.rb` is the one file that touches Steep, and `lib/railscan/scarp_project.rb` the one that reads scarp. Reflect also answers about each class, method, and constant the app's own signature files declare, which railscan hands it as a file of plain names, and `lib/railscan/false_signatures.rb` holds what those files claim to what the app answered.

## Requirements

Ruby 3.3 or later, and Steep 2.1. railscan is tested with Rails 8.1.4.1 and SQLite.

## License

MIT. See [LICENSE](LICENSE).

[Japanese](README.ja.md)

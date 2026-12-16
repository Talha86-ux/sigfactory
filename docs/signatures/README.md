# Generated signatures and Rails features

[sigfactory](../../README.md)

## The app's own classes

### Rails routes and views

On Rails 8 and later, `sigfactory templates DIR` writes the Ruby calls that the router makes as well as the compiled views. Each route keeps the line of its source file. One `resources` line can give several calls. The checker reads the calls without running a controller. Turn on `Sigfactory.check_templates` to see a missing action in `sigfactory check`.

In `templates.json`, each entry in `routes` names the source path and its compiled file. The same `calls.json` holds calls from routes and views. A template lists the actions that can render it by default in `default_render`. A route without a fixed destination or a source line in the app goes in `unsettled_routes` with its reason, its location when known, and the controllers it may reach. A star means any controller. The reader never runs a Rack endpoint to find a destination.

### Basic skeletons

Every class and module that the app's autoloaders load from inside the app's root gets a skeleton: its superclass, the modules it mixes in with `include`, `prepend`, or `extend`, its constants, and each method its own files define, with the visibility and parameters Ruby reports. Every parameter and return type is `untyped`, `initialize` returns `void`, and every method takes an optional block. A call with the wrong number of arguments, a keyword the method does not take, or a method the class does not have is an error; nothing else is.

An Action Cable channel also answers each identifier of the app's connection (such as `current_user` from `identified_by :current_user`), untyped, because Action Cable defines those methods on the channel only when a client subscribes.

```rbs
# sig/sigfactory/shipping_quote.rbs
class ::ShippingQuote
  RATES: untyped
  def carrier: () ?{ (?) -> untyped } -> untyped
  def initialize: (untyped parcel, ?untyped carrier, ?express: untyped) ?{ (?) -> untyped } -> void
  private def rate: (untyped zone) ?{ (?) -> untyped } -> untyped
  def self.cheapest: (untyped parcel, ?untyped carriers) ?{ (?) -> untyped } -> untyped
end
```

The app's own code is what the autoloaders load from directories inside the app's root, excluding `vendor/` and the directories gems are installed in. Every autoloaded file is an input of the facts. Tests, initializers, and files the app requires by hand are not autoloaded, so the booted app does not show them to sigfactory.

### `Data`, `Struct`, and generic superclasses

- A `Data` class gets a reader for each member and both positional and keyword forms of `new` and `[]`, as its own `initialize` allows.
- A `Struct` class also gets a writer for each member, and the forms of `new` its `keyword_init` allows.
- A superclass that RBS knows only as generic (such as `KeyError`) takes `untyped` for each type parameter.
- A class that prepends a module declares it with `prepend`.

### Modules, concerns, and library mixins

- **Common superclass self type.** A module that classes include gets, as its self type, the nearest class they all descend from. A module that extends `ActiveSupport::Concern` runs its `included` block with that class as self (and its `prepended` block when a class prepends it).
- **Model concerns.** A module included by one model alone also gets `<Model>::_Record`—the interface holding the model's columns, associations, and other record methods, plus public methods defined by the model and its other modules that sigfactory writes untyped—so the concern can call them. A model that no such module takes declares those methods on itself and has no `_Record`, so a call reaches the class's own declaration, which a refactoring tool can follow. A model that one takes keeps on `_Record` only what the module's text can call, and declares the rest on itself. Its `included` block runs with the model itself as self (so a scope there can call the model's query methods), and its other methods run with the model as self (so they can call the model's private methods). A module included by several models alone gets `<Module>::_Shared` for the record methods every one of those models defines alike (such as a shared association), and its `self.class` answers its class methods too.
- **Who stands behind an interface.** An interface is structural, so a tool that follows a call through one, such as a rename, has to assume that any object with the method may be the receiver. A module with `<Module>::_Shared` runs on one of the models that include it, so when the booted app says those models alone mix it in, `sigfactory check` reads each of its defs with self as their union (`# @type self: ::Coupon | ::Customer`, added at the end of the def's line, so no line moves). A call there reaches each model's own method. A tool that reads the app's code with the signatures alone does not see that note, so the interface also carries an annotation that names the models, `%a{implemented_by: ::Coupon, ::Customer}`. `<Model>::_Unsaved`, the type of a record before its row is written, has no class of its own, so it carries the annotation with the class behind it, `%a{implemented_by: ::Order}`. For either, every receiver is an object of a listed class or of a subclass of one. The list is exact or absent: when a library class also mixes the module in, sigfactory writes neither. Neither changes what a saved record or a model's own code is checked against.
- **Library mixins.** A module the app mixes into one library class (as `ActiveSupport.on_load(:active_record) { include M }`, `ActiveStorage::Attachment.include M`, or `prepend` does) runs its methods and `included` block on that class. A module the app extends one library class with (as `ActiveRecord::Base.singleton_class.prepend M` does) runs its methods on the class itself. A source-only module mixed into several library classes (such as one an initializer includes into Active Storage's controllers) gets the nearest common superclass as its self type.
- **Methods added to library classes.** A method the app's own files define on a library class (as in `ActiveSupport.on_load(:active_storage_blob) { def accessible_to?(user) ... }`) is declared untyped on that class unless a signature already declares it. So is a public method a library defines on its own class (such as `set` on `ActiveSupport::CurrentAttributes`) when no signature declares it on the class, its included/extended modules or interfaces, or its ancestors; C methods, standard library methods, and `new` are left to RBS. `sigfactory untyped` lists each class and how many methods it received.
- **Namespaces.** A directory-only namespace is a module. When the app opens a gem's namespace (such as `lib/active_search/`), the namespace keeps the gem's methods, and the gem's classes and modules in it are read from outside with their methods unless the app's files define a method in them.

### View helpers

A helper module that Rails mixes into views gets `ActionView::Base` and the route helpers. It also gets an interface `<Helper>::_View` in its self type containing the public methods of the app's other helper modules, gem helper modules without signatures (such as `turbo_frame_tag`), and `helper_method` methods present in every view it is mixed into, so one helper can call another. Only the app's own controllers and mailers are considered: Rails also mixes app helpers into gem controllers whose templates do not call them.

### Gem classes without signatures

When the app's code descends from, includes, or extends a class or module that no signature the app reads declares (such as a gem missing from the RBS collection), sigfactory writes a skeleton for it from the booted app: its methods with the parameters Ruby reports, plus its superclass and mixins where known.

It does the same for enclosing namespaces (so the name resolves) and for constants the checked code names directly (such as `Resque.enqueue` or `rescue SQLite3::Exception`): sigfactory collects every unresolved constant referenced by checked files and asks the booted app what each resolves to where it is written. `sigfactory untyped` lists each one with its gem.

A standard library class that RBS ships signatures for (such as `Net::HTTP`) gets no skeleton: `sigfactory untyped` advises adding `library "net-http"` to the `Steepfile` instead. A checked file that starts referencing a new constant triggers a fresh read of the app. sigfactory reads these only once an RBS collection is installed, because before that it cannot tell which classes already have signatures.

### Library methods with a checked type

sigfactory ships a few types of library methods that no signature the app reads may declare, each with the body of the method it was checked against: `ActionController::StrongParameters#params` is `() -> ::ActionController::Parameters`, a controller's `flash` is `() -> ::ActionDispatch::Flash::FlashHash`, its `session` is `() -> (::ActionDispatch::Request::Session | ::Rack::Session::Abstract::SessionHash)`, `ActionController::Metal#request` is `() -> ::ActionDispatch::Request`, `ActionController::Metal#response` is `() -> ::ActionDispatch::Response`, and `ActiveModel::Validations#errors` is `() -> ::ActiveModel::Errors`. The session is a request's `Session`, or a controller test's `ActionController::TestSession`, which is a `SessionHash`. `ActionDispatch::TestProcess` and `ActionView::Helpers::ControllerHelper` give the same `flash` and `session`, since in a test they answer the names ahead of the controller's. The booted app reports which body of each such method it holds and whether the class answers the name with it. The type goes into the skeleton only when both hold; else the method stays untyped, and `sigfactory untyped` names what differs: another body of the method (update sigfactory), or a module of the app or a gem that answers the name first (declare the method in the app's own signature files). An app whose RBS collection declares the method keeps the collection's type.

`request` and `response` are Ruby's own readers of `@_request` and `@_response`, which Action Pack writes when it dispatches a request. The type of each is the type of what was written there, so the booted app must say that the method is still that reader, and the type is written only while no file of the app's checked code writes the variable (with `=`, `||=`, or `instance_variable_set` and the name as a literal) and none calls a public method of Action Pack that writes what it is given there: `set_request!`, `request=`, and `dispatch` for `request`, and `set_response!`, `response=`, and `dispatch` for `response` (by name, or through `send`, `public_send`, `__send__`, or `method` with the name as a literal). A controller's and a view's `flash` and `session` read the controller's request, so they stay untyped wherever `request` would for a write or a call. `errors` keeps its value in `@errors`, and stays untyped where a file of the checked code writes `@errors` the same ways. A write on self in the body or a def of a class does not count for any of these variables when it cannot land on an object of the library's class or module that reads it: when the class and every class below it in the checked code name no superclass but Object or classes of the app that lead to none, and mix in only modules of the app that do not lead to the reader, as the booted app agrees, since such an object cannot answer the library's method. Before dispatch the readers give `nil`, so the types take for granted that a controller reads them inside a request; `sigfactory assumed` prints that sentence for each such type the app gets.

In a mailbox, `inbound_email` is `() -> ::ActionMailbox::InboundEmail` and `mail` is `() -> ::Mail::Message`. `inbound_email` is Ruby's own reader of `@inbound_email`, which a mailbox keeps from `new`; `mail` is a `delegate` line that calls `mail` on it, which parses the source once with `Mail.new`. So both stay untyped where a file of the app's checked code writes `@inbound_email`. A call to `show` on an unrelated object leaves the types in place. `sigfactory assumed` says that Action Mailbox makes each mailbox with the inbound email it routes, and that the app never writes `@mail` of an inbound email.

In a mailer, `message` is `() -> ::Mail::Message` and `mail` is `(?untyped headers) ?{ (untyped) -> untyped } -> ::Mail::Message`. `message` is Ruby's own reader of `@_message`, where a mailer keeps the `Mail.new` it makes in `initialize`; `mail` fills that message and gives it. Both stay untyped where a file of the app's checked code writes `@_message`, or calls a method named `process` or `message=`: Action Mailer's `process` writes a `NullMail` there after an action that never called `mail`. `sigfactory assumed` says that the app reads `mail` and `message` inside the mailer's action. `deliver_now` and `deliver_later` stay untyped: a `rescue_from` handler, a halted callback, or the configured delivery job decides what each gives.

`Rails.application` is `() -> ::Shop::Application`, the app's own subclass of `Rails::Application`, which the booted app names. Railties keeps the instance in `@application`, so the type stays untyped where a file of the app's checked code calls `Rails.application =` or writes `@application` on an object that may be `Rails`. When the object has its own methods, `Rails.application` returns `::Sigfactory::ApplicationObject`. This class exists only in RBS. It inherits from the app's application class and declares the object's methods with the parameters Ruby reports and untyped results. An override replaces the inherited signature. The class and `Rails::Application` get untyped skeletons with the methods the booted app reports. `sigfactory assumed` says that the application installed at boot stays the instance of that class.

### Result types from the method bodies

This is off by default. One line in `config/sigfactory.rb` turns it on:

```ruby
Sigfactory.types_from_bodies = true
```

Then `sigfactory rbs` and `sigfactory check` write the skeletons, ask the checker what type it gives the body of each method of the app's own and each value the code writes to an instance variable, write those types, and ask again, until a round changes nothing. A type written this way is one the checker accepted the code at, over the signatures the app reads. sigfactory stops after 12 rounds, keeps the types the last two rounds agree on, and says so in one line.

```rbs
# sig/sigfactory/shelf_tag.rbs
class ::ShelfTag
  @size: ::Integer
  def first: () ?{ (?) -> untyped } -> ::String
  def second: () ?{ (?) -> untyped } -> ::String
  def size: () ?{ (?) -> untyped } -> ::Integer
  def third: () ?{ (?) -> untyped } -> ::String
end
```

- A method gets a type only when the end of its body and each `return` have one, and none of them is `untyped` as a whole or `self`, `instance`, `class`, `top`, `void`, or `bot`. The type is their union.
- A method that a signature the app reads declares keeps that declaration. So does `initialize`, a writer (`name=`), a method with overloads, a method the app's files define twice, a method defined in a block, and a method that overrides one that a signature declares.
- The methods of one name that override each other in the app's own classes and modules get one type or none: the checker does not hold an override to the method it overrides.
- An instance variable gets the union of the values its class writes, and `nil` unless every path through `initialize` writes it before use. In an app a write before each read can also settle it, for example in a callback. A read by `@x ||= v` needs no write before it: the nil it can find goes nowhere, since `v` takes its place. So a memo that only `@x ||= v` takes has no nil. `&&=` and `+=` hand on the old value, and a bare read, `defined?`, `instance_variable_get`, or a read in `v` can see the nil, so each of them still needs a write first. A variable with an attribute writer, one that a module writes, one written outside an instance method, and one that another class of the same inheritance line writes too stay untyped.
- A value is untyped where a call in it chose one of several overloads by an untyped argument: the checker takes the first overload such an argument fits, so `Array(value)` with an untyped `value` would get the empty tuple of `Array(nil)`.
- A value is untyped where one of the values it can end with is untyped: the checker joins `y` of `if x then y end` with `nil` into `nil` when `y` is untyped.
- A predicate's type, such as the result of `nil?`, is written as `bool`.
- A result type is never taken from a call site.

The same rounds type the parameters of the app's own private methods and of each `initialize` from every call that reaches them:

```rbs
class ::Tally
  def initialize: (::Integer base, ?::Integer step) ?{ (?) -> untyped } -> void
  private def scaled: (::Integer | nil value, ::Integer by) ?{ (?) -> untyped } -> ::Integer
end
```

- Ruby lets only the instances of a class call its private method, so every call of it is a call the checker reads. `Tally.new(3, 2)` hands its arguments to `initialize`, also through a subclass that has no `initialize` of its own.
- A parameter gets the union of the types of the values every call passes, and `nil` only when a call passes `nil` or a value that may be `nil`. A typed parameter types the body, so the next round can type more.
- A parameter stays untyped when one call passes an untyped value, or leaves it to its default. All the parameters of the method stay untyped when a call passes a splat, a keyword splat, or forwarded arguments; when the method has no call the checker read; and when something may reach it without the checker saying so: a symbol or a string of its name anywhere in the checked code (`before_save :pack`), a `send` or `method` in its class whose name is no literal, a `send` on a receiver that may be one of its instances, a call of the name the checker could not resolve, or a method of the same name above or below it. A helper module's methods stay untyped while the check does not read the templates.
- An `initialize` stays untyped where something may build the class without a call of `new` that the checker resolves: a `new` on an untyped receiver anywhere, `Class.new` of the class, `allocate`, a module's or a `Data` or `Struct` class's `initialize`, a class that inherits from a library class (a model, a controller, a job, an exception), a class that defines its own `new`, and a subclass's `initialize` that may reach it through `super`.
- A rest, a keyword rest, and a block parameter stay untyped, and so do the parameters of public methods.

`sigfactory untyped` names each method and variable that stays untyped and why. The types are kept in `.sigfactory/results.json` with a key of what they depend on: the facts, the app's own signature files, the `Steepfile`, the collection's lock, each checked file, and sigfactory's own code. A run with none of them changed asks the checker nothing, and `sigfactory check --frozen` stops when the file does not match the code. Commit it with the facts. Each round is one type check of every checked file, with Steep, also where scarp checks the code: scarp does not yet give the type of the write in `@x ||= value`, or say which overload an untyped argument chose. On two open-source Rails apps the rounds took 34 seconds (3 rounds) and 171 seconds (5 rounds).

### Tests and other non-autoloaded code

A Ruby file the `Steepfile` checks that the autoloaders do not load (such as a test, or a file ignored by `autoload_lib(ignore: %w[ext])`) gets a skeleton read from source with Prism on every run. The facts do not store it, so editing a test never requires rebooting the app. To type check tests, add `test` to `Steepfile`:

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app", "test"
end
```

`sigfactory init` writes `check "app", "lib"` and leaves `test` to the app.

From source, sigfactory extracts what the text settles:

- Superclass and `include`/`extend` modules (resolved innermost-first through enclosing nesting, as Ruby does) and constants.
- Methods defined with `def`, `attr_reader`, `attr_writer`, `attr_accessor`, `alias`, `alias_method`, or Active Support's `delegate` (public unless `private: true`, regardless of surrounding visibility), with visibility and parameters.
- Classes, modules, and constants inside `ActiveSupport.on_load`, `Rails.application.config.to_prepare`, `Rails.application.reloader.to_prepare`, or `after_initialize` blocks (read as if written around the block; methods and macros in those blocks run on the framework's class and are not read).
- `Struct.new` and `Data.define` with literal members.
- Each method called on `tag` (such as `tag.lexxy_prompt`), emitted as an untyped method on Action View's tag builder unless already declared.

A class that autoloaders also load keeps the shape Ruby reported and gains only the methods and constants defined in source alone. A method defined differently in two files takes any arguments and is public. What the text does not settle is omitted: `define_method`, `def` inside a block or condition, classes inside other blocks, nested `class Admin::Report` inside another class/module, and `prepend`.

Rails runs `test`, `setup`, and `teardown` blocks with the test instance as self. Because Rails signatures give those blocks no self type, Steep would read assertions as class calls. When the app reopens or subclasses `ActiveSupport::TestCase`, sigfactory declares them in `sig/sigfactory/active_support/test_case.rbs`:

```rbs
class ::ActiveSupport::TestCase
  def self.test: (untyped name) ?{ () [self: instance] -> untyped } -> untyped
  def self.setup: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
  def self.teardown: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
  def regular: (?untyped name) ?{ (?) -> untyped } -> untyped
end
```

Block methods declared by the app's own signature files are left to those files. The example app's `test/` checks with no diagnostic, and a misspelled column in a test is reported just like in `app/`:

```
test/models/order_test.rb:16:29: [error] Order has no column staus. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
```

RSpec runs the block of each example group (`describe`, `context`, and their `x` and `f` forms, with or without `RSpec.`) on a new class, and runs its examples, hooks, and `let` blocks with an instance of that class as self. In a checked file that the autoloaders do not load, sigfactory reads each group as a class of its own, `Sigfactory::Specs::<Path>L<line>`, which inherits from the group around it, or from `RSpec::Core::ExampleGroup` at the top. A `def` in the group, and the name of each `let`, `let!`, and `subject`, become untyped methods of that class, so a typo in a helper's name is reported where it is written. sigfactory writes the group's DSL on its singleton, with an instance of the group as the self of `it`, `before`, `let`, and the other example blocks, and adds `# @implements` to the line that opens the group's block, so Steep and scarp read the block as the class body. A group whose block is written with braces or has more after `do` on its line, a `shared_examples` block, and a group inside another block keep the self they had.
A module that `config.include` names alone in an `RSpec.configure` block at the top of a checked file, such as `config.include FactoryBot::Syntax::Methods`, is included in each outermost group, so every group answers its methods. A module that metadata chooses, such as `config.include Helpers, type: :feature`, is not, because it reaches only some groups.
rspec-core also mixes `RSpec::Matchers` and `RSpec::Mocks::ExampleMethods` into every group, unless the app expects or mocks with another framework. A boot in development usually does not load them. So sigfactory reads, without running them, the files that `test/test_helper.rb`, `spec/spec_helper.rb`, and `spec/rails_helper.rb` name to `require` with a literal string, and the ones those name to `require_relative` under `test/` or `spec/`. After every other fact is read, Reflect requires each such file that is a lib file of a gem in the app's bundle, such as `rspec/rails`, and describes the two modules, once they answer, as it describes any class outside the app, untyped. It never requires a file of the app, and never a file of Rails: `rails/test_help` keeps the test database's schema when it is required. The facts keep each file in `test_libraries`, with the helper that names it, the gem, why it was not required, or the class of the error where the require raised or exited. Each outermost group includes the modules, except where a checked file sets `config.expect_with` or `config.mock_with` to something other than `:rspec`. A class or module that the checked code names and that answers only once such a file is required, such as `Capybara::DSL` where `test/test_helper.rb` requires `capybara/rails` and includes it in `ActionDispatch::IntegrationTest`, is described the same way, in a Minitest test as in a spec. A predicate matcher such as `be_placed`, which RSpec answers through `method_missing`, is still reported.

**What stays noisy in tests.** Calls to undeclared helpers (such as `visit` or `assert_text` when the collection lacks signatures for the underlying library) produce missing-method diagnostics. Subclasses of `ActionDispatch::IntegrationTest` and `ActionDispatch::SystemTestCase` answer route helpers. A test class whose superclass no signature declares is written without it, so its blocks run with the class as self. `sigfactory baseline` holds these so checks report only new issues.

### What the app declares wins

The app's own signature files are `.rbs` files under `sig/` outside `sig/sigfactory/`, including `sig/generated/` written by `rbs-inline`. sigfactory omits anything they declare: methods, attributes, aliases, constants, and superclasses—including on models.

```ruby
# app/services/payments/card_charge.rb
# rbs_inline: enabled

  #: () -> Money
  def amount = @order.total
```

After `bundle exec rbs-inline --output=sig/generated app`:

```
$ bundle exec sigfactory rbs
removed sig/sigfactory/payments/card_charge.rbs
```

Because `rbs-inline` declares every method in an enabled file, sigfactory's skeleton had nothing left to say. A handwritten `.rbs` file can declare a single method (e.g., `test/fixture/shop/sig/shipping_quote.rbs` declares `ShippingQuote#price`), and sigfactory omits only that method while keeping the rest. A class fully declared by the app gets no file from sigfactory.

sigfactory writes one file per class or module at the path matching its name (`Payments::CardCharge` -> `sig/sigfactory/payments/card_charge.rbs`, with a model's skeleton inside its model file), so changing one class touches one file and deleted classes have their files removed.

### Block self types, controller macros, and `belongs_to` defaults

- **Methods defined in a block.** Steep attributes a `def` inside a block to the enclosing class, whereas Ruby defines it on the block's receiver. sigfactory appends `# @implements` or `# @type self` comments at the end of the opening line in the text passed to the checker (never modifying files on disk, and never shifting lines or columns):
  - `X = Data.define(...) do`, `Struct.new`, `Class.new`, `Module.new` -> `# @implements ::X`
  - Concern `class_methods do` -> `# @implements ::Concern::ClassMethods`, with `# @type self: singleton(::Model)` on each `def` line (same `@type self` for `module ClassMethods`)
  - `ActiveSupport.on_load(:active_storage_blob) do` -> `# @implements ::ActiveStorage::Blob` when defining methods, or `# @type self: singleton(::ActiveStorage::Blob)` otherwise
  - `has_many :items do` -> `# @implements ::Model::ItemsAssociationExtension`, with `# @type self: ::Item::ActiveRecord_Associations_CollectionProxy & ::Model::ItemsAssociationExtension` on each `def` line when every extending association targets one model
  - Instance callbacks (`before_action do`, `before_save do`, `rescue_from KeyError do`, `content_security_policy do |policy|`) -> `# @type self: ::Klass` (or `::ApplicationController & ::Concern` in a shared concern)
  - Blocks are left untouched when no signature declares the name, when the line already ends with a comment, or for endless `def` methods in `class_methods` or association extensions. For scarp, sigfactory runs it in a temporary directory linking to the app's files and holding the modified ones.
- **Controller macro lambdas.** sigfactory gives each controller its own overloads for `rate_limit` (`by:`, `with:`), `protect_from_forgery` / `content_security_policy` / `allow_browser` (`if:`, `unless:`, `block:`), and `etag` so their lambdas and blocks receive the controller as self (with separate overloads for Symbol arguments).
- **`belongs_to` default lambdas.** sigfactory adds an overload for `belongs_to :account, default: -> { board.account }` whose `default:` lambda takes the model instance as self.
- **Private constants.** Constants hidden with `private_constant` are read from source and emitted as plain constants (RBS has no private constants), so code inside the class can reference them (though Steep will also allow external access that Ruby rejects).

### What Steep cannot follow

Some valid Ruby that skeletons describe accurately still draws diagnostics because Steep interprets it differently:

- A `def` inside an unmarked block (such as a scope block, or an endless `def` inside `class_methods` or an association block) is attributed to the enclosing class.
- A lambda in a class body (such as a scope body or `rescue_from ..., with: -> { ... }`) is typed with the class as self.
- Splats (`new(*values)`, `new(**hash)`) passed into required parameters are refused.

The example app shows three of these (the last two come from a scope block in `Order`):

```
app/models/concerns/labelled.rb:8:30: [error] Type `singleton(::ApplicationRecord)` does not have method `order`
app/models/concerns/labelled.rb:12:8: [warning] Method `::Labelled#label_prefix` is not declared in RBS
app/models/order.rb:21:8: [warning] Method `::Order#newest_first` is not declared in RBS
app/models/order.rb:21:23: [error] Type `::Order` does not have method `order`
```

## What sigfactory does with each feature

Each row is one family of Rails features: what sigfactory writes for it, and what stays untyped. Exact means that Steep refuses a wrong call and accepts a correct one.

| Feature | What sigfactory writes | Exact or untyped |
|---|---|---|
| Columns | a reader, a writer, `x?`, and the dirty-tracking methods of each column | exact. A JSON or serialized column, or a type sigfactory does not know, is untyped until `config/sigfactory.rb` declares it |
| Attributes with no column (`attribute`) | the same methods, and a keyword of `new`, `update`, and `assign_attributes` | exact. No query condition takes one |
| `alias_attribute` | the column's methods under the alias, and the alias in every condition, assignment, and column literal | exact |
| Query conditions (`where`, `find_by`, `exists?`, `rewhere`, `destroy_by`, `where.not`) | a keyword for each column and alias, with the types it takes | exact. Raw SQL, a nested condition, and a string key are untyped |
| `first`, `last`, `take` | on a model, a relation or a collection proxy | a record or nil without a count, an array of records with an integer count |
| `none` | on a model, a relation or a collection proxy | an empty relation of the same model |
| `find_signed` | on a model, a relation or a collection proxy | a record or nil. The signed id stays untyped |
| `first!`, `last!`, `take!` | without a count | one record or a raised error |
| `or` | another relation of the same model | a relation of that model |
| Column names (`order`, `pluck`, `pick`, `select`, `group`, `calculate`, `maximum`) | a symbol for each column and alias | exact. A string is not checked |
| Writes past the writers (`update_columns`, `update_column`, `increment!`, `toggle!`) | a keyword or a symbol for each column. `increment` and `toggle` take any attribute | exact for columns. In the unreleased version, `update_column` and `update_columns` also accept `touch:` on Rails 8.1 and later. Its value is `untyped` |
| `in_batches` (unreleased) | on a model, relation or association proxy | without a block, returns a `BatchEnumerator`. With a block, yields a relation of the model for each batch |
| `find_each`, `find_in_batches` (unreleased) | on a model, relation or association proxy | with a block, yields each record of the model (`find_each`) or an array of them for each batch (`find_in_batches`) and returns nil. Without a block, returns an `Enumerator` of what the block would take. Where the app defines either method again, it stays `untyped` |
| Associations | the reader, the writer, `build_x`, `create_x`, `x_ids`, and a symbol in `includes`, `joins`, `where.missing`, and `where.associated` | exact. A polymorphic association is untyped |
| Association extensions (`extend:` or a block) | the reader returns the proxy together with the modules | exact on the reader. A relation chained from it, such as by `where`, does not answer them, so Steep refuses that call |
| Enums | the predicates, the bang methods, the scopes, and the labels as the column's values | exact |
| Scopes | a class method of the model, its relation, and its proxy, and the methods of a scope's block through the interface `_Scope_<name>` | the arguments are untyped. A relation chained from the scope does not answer the block's methods, so Steep refuses that call |
| Methods Rails generates (`has_secure_password`, `has_secure_token`, `accepts_nested_attributes_for`, `delegated_type`, store accessors, attachments, and class methods such as `thread_mattr_accessor`'s) | each method with the parameters Ruby reports | the returns are untyped |
| `delegate_missing_to` | for an association to one model, each public method of that model that the record does not answer itself | the returns are untyped. Any other target declares nothing, and `sigfactory untyped` lists it |
| A model's class methods on a relation or a proxy | each public class method that the app's files give the model, and each one Rails defines for this model alone, such as `find_by_password_reset_token` for `has_secure_password` | untyped |
| A model with no table | the query methods | untyped, and `sigfactory untyped` lists it |
| Route helpers | each `_path` and `_url` helper, where Rails includes them and in a module that every class including it has them in, on `Rails.application.routes.url_helpers` itself, and in an integration test and a system test; `main_app` wherever Rails includes it, an engine's controller too, which answers the same helpers; `polymorphic_url` and `polymorphic_path`, with their `edit_` and `new_` forms, beside the `_url` helpers | the returns are `String`, the arguments untyped |
| A module a gem mixes into a Rails class the app stands on, such as `ActionController::Base` | the include or extend on that class, and the module's skeleton when no signature declares it | the module's methods untyped |
| Options set on `Rails.application.config`, such as `config.app_version = ...` | a reader and a writer of each on `Rails::Application::Configuration`, where the Rails signatures declare neither | untyped |
| Mailers | each action as a class method, and after `with` | the returns are the delivery together with `Mail::Message`, the arguments untyped |
| `CurrentAttributes` | each public instance method as a class method | untyped |
| The app's other classes and modules | a skeleton: the superclass, the mixins, the constants, and each method with its parameters | the shape is exact, every type untyped |
| `record[:name]` and `read_attribute` | nothing beyond the Rails signatures | untyped: a record loaded with a custom `select` answers names the schema does not have |
| Code the Steepfile checks and the autoloaders do not load, such as tests | a skeleton read from the source, and the blocks of `test`, `setup`, and `teardown` with the test as self | the shape is exact where the source settles it, every type untyped |
| Initializers, and files the app requires by hand that the Steepfile does not check | nothing | not read |

---

[Japanese](README.ja.md)

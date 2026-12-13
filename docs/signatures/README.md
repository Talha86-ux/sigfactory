# Generated signatures and Rails features

[sigfactory](../../README.md)

## The app's own classes

Every class and module that the app's autoloaders load from inside the app's root gets a skeleton: its superclass, the modules it mixes in with `include`, `prepend` or `extend`, its constants, and each method its own files define, with the visibility and the parameters Ruby reports. Every parameter and every return is `untyped`, `initialize` returns `void`, and every method takes an optional block. A call with the wrong number of arguments, a keyword the method does not take, or a method the class does not have is an error. Nothing else is. An Action Cable channel also answers each identifier of the app's connection, such as `current_user` from `identified_by :current_user`, untyped, because Action Cable defines those methods on the channel only when a client subscribes.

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

A `Data` class gets a reader for each member and both forms of `new` and `[]`, as its own `initialize` allows. A `Struct` class also gets a writer for each member, and the forms of `new` its `keyword_init` allows. A superclass that RBS knows only as generic, such as `KeyError`, takes `untyped` for each type parameter. A module that classes include gets, as its self type, the nearest class they all descend from, and a module that extends `ActiveSupport::Concern` runs its `included` block with that class as self, and its `prepended` block too when a class prepends it. A class that prepends a module says so with `prepend`. A module that one model alone includes also gets `<Model>::_Record`, the interface that holds the model's columns, associations, and the rest of its record methods, with the public methods the model and its other modules define that sigfactory writes untyped, so a concern can call them, and its `included` block runs with the model itself as self, so a scope there calls the model's query methods; its other methods run with the model as self, so they can call the model's private methods too. A module that several models alone include gets `<Module>::_Shared`, the record methods every one of those models writes alike, such as an association they all have, and its `self.class` answers its class methods too. A module that the app mixes into one library class, as `ActiveSupport.on_load(:active_record) { include M }`, `ActiveStorage::Attachment.include M`, or a `prepend` does, runs its methods and its `included` block on that class. A module that the app extends one library class with, as `ActiveRecord::Base.singleton_class.prepend M` does, runs its methods on the class itself. A module that the app mixes into several library classes and that only the source defines, such as one an initializer includes into Active Storage's controllers, gets as its self type the nearest class they all descend from. A method the app's own files define on a library class, as in `ActiveSupport.on_load(:active_storage_blob) do def accessible_to?(user)`, is declared on that class, untyped, unless a signature declares it. So is a public method that a library defines on its own class, such as `set` that Active Support defines on `ActiveSupport::CurrentAttributes`, when no signature declares it on the class, on a module or an interface the signature includes or extends, or on any of the class's ancestors; a method written in C, one of a standard library, and `new` are left to RBS. `sigfactory untyped` names each class and how many methods it got. A helper module that Rails mixes into views gets `ActionView::Base` and the route helpers. It also gets, as an interface `<Helper>::_View` in its self type, the public methods of the app's other helper modules, of the helper modules a gem adds that no signature declares (such as `turbo_frame_tag`), and the `helper_method` methods that every view it is mixed into has, so one helper can call another. The views are those of the app's own controllers and mailers: Rails mixes the app's helpers into a gem's controllers too, whose templates call none of them. A namespace that is only a directory is a module. When the app opens a gem's namespace, as with a `lib/active_search/` directory of its own, the namespace keeps the gem's methods, and the gem's classes and modules in it are the gem's: each is read from outside, with its methods, unless the app's files define a method in it.

The app's own code is what the autoloaders load from directories inside the app's root, except `vendor/` and the directories gems are installed in. Every autoloaded file is an input of the facts. Tests, initializers, and files the app requires by hand are not autoloaded, so the booted app does not show them to sigfactory.

**Classes and modules of a gem with no signature.** When the app's code descends from, includes, or extends a class or module that no signature the app reads declares, such as a gem's that the RBS collection has no signatures for, sigfactory writes a skeleton of it too, from the booted app: the methods it defines, with the parameters Ruby reports, and its superclass and mixins where a signature knows them. It does the same for the classes and modules that hold it, so the name resolves, and for one the code names directly, such as `Resque.enqueue` or `rescue SQLite3::Exception`: sigfactory reads every constant the checked files name that nothing it reads defines, and asks the booted app what each means where it is written, as Ruby looks it up. `sigfactory untyped` lists each one, with the gem it comes from. A class of a standard library that RBS ships signatures for, such as `Net::HTTP`, gets no skeleton: `sigfactory untyped` says to add `library "net-http"` to the Steepfile instead. A checked file that names a constant the app was not asked about, such as a test that starts to use a gem, makes sigfactory read the app again. sigfactory reads these only once the RBS collection is installed, because before that it cannot tell which classes have a signature.

**Tests and other code the autoloaders do not load.** A Ruby file the Steepfile checks that the autoloaders do not load, such as a test, gets a skeleton too, read from its source. So does a file that the autoloaders ignore inside a directory they load, such as `lib/ext` under `autoload_lib(ignore: %w[ext])`. sigfactory reads it with Prism on every run and the facts do not keep it, so a changed test needs no new read of the app. To type check the tests, add `test` to the check line:

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app", "test"
end
```

`sigfactory init` writes `check "app", "lib"` and leaves `test` to the app.

The source gives each class and module what the text settles: its superclass and the modules it includes and extends, each name resolved through the classes and modules it is written in, innermost first, as Ruby looks up a constant; its constants; and each method it defines with `def`, `attr_reader`, `attr_writer`, `attr_accessor`, `alias`, `alias_method`, or Active Support's `delegate`, with its visibility and the parameters Ruby would report. A method from `delegate` is public unless `private: true` says otherwise, whatever visibility is around it, as Active Support defines it. A class, a module, or a constant in the block of `ActiveSupport.on_load`, `Rails.application.config.to_prepare`, `Rails.application.reloader.to_prepare`, or `after_initialize` is read as if written around the block, because Rails runs the block once the framework loads or the app is prepared, and a block defines a constant where it is written; the methods and macros in that block run on the framework's class and are not read. A `Struct.new` or `Data.define` with literal members is a record, as in `app/`. A class the autoloaders also load keeps the shape Ruby reported for it and gains only the methods and constants the source alone defines. A method that two files define in two ways takes any arguments and is public, because which file loads last is not in the text. What the text does not settle is not written: a method from `define_method`, a `def` inside a block or a condition, a class inside any other block, a class written with its namespace, such as `class Admin::Report`, inside another class or module, and `prepend`. Each name the checked code calls on `tag`, such as `tag.lexxy_prompt`, becomes an untyped method of Action View's tag builder, which answers any name with an element of that name, unless a signature declares it.

Rails runs the blocks of `test`, `setup`, and `teardown` with the test as self. The Rails signatures give those blocks no self, so Steep would read every assertion in them as a call on the class. When the app's code reopens or subclasses `ActiveSupport::TestCase`, sigfactory says so in `sig/sigfactory/active_support/test_case.rbs`. In the example app, `test/test_helper.rb` adds the helper `regular`:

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

**What stays noisy in tests.** A call to a helper that no signature the app reads declares is a missing method: a system test's `visit` or `assert_text` when the collection holds no signatures for the library behind them. A test whose superclass is `ActionDispatch::IntegrationTest` or `ActionDispatch::SystemTestCase` answers the route helpers, as Rails makes it. A test class whose superclass no signature declares is written without it, so its blocks run with the class as self. `sigfactory baseline` holds these, so a check prints only what is new.

**What the app declares wins.** The app's own signature files are the `.rbs` files under `sig/` outside `sig/sigfactory/`, so the files rbs-inline writes to `sig/generated/` are among them. sigfactory leaves out whatever they declare: a method, an attribute, an alias, a constant, and a superclass. That holds for a model's methods too. Three lines of rbs-inline give one method a real type:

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

rbs-inline declares every method of a file it is enabled in, untyped where the file says no type, so sigfactory's skeleton of that class had nothing left to say. A signature file written by hand can declare one method alone: `test/fixture/shop/sig/shipping_quote.rbs` declares `ShippingQuote#price`, and the skeleton above leaves out that method and keeps the rest. A class the app's files declare whole gets no file from sigfactory. Steep reads only what the Steepfile names, so give it `signature "sig"`.

sigfactory writes one file per class or module, at the path of its name: `Payments::CardCharge` is `sig/sigfactory/payments/card_charge.rbs`, and a model's skeleton is part of the model's file. A change to one class is then a change to one file, and the file of a class that is gone is removed with it.

**Methods defined in a block.** Steep counts a method defined in a block as a method of the class around the block, but Ruby defines it on the class or module the block runs on. sigfactory tells the checker which one, with a comment it adds at the end of the line the block opens on, in the text it hands the checker and never in the app's file, so no line and no column moves. `X = Data.define(...) do`, `Struct.new`, `Class.new`, and `Module.new` get `# @implements ::X`. A concern's `class_methods do` gets `# @implements ::Concern::ClassMethods`, and each method in it gets `# @type self: singleton(::Model)` on its `def` line, where the model is the one that includes the concern, or the concern's self type: the methods run on that class. A concern's own `module ClassMethods` needs no `@implements`, and its methods get the same `@type self`. A block of `ActiveSupport.on_load(:active_storage_blob) do` gets `# @implements ::ActiveStorage::Blob`, the class Rails ran it on, when it defines methods, and `# @type self: singleton(::ActiveStorage::Blob)` when it does not. The block of `has_many :items do`, in the model or in a concern's `included do`, gets `# @implements ::Model::ItemsAssociationExtension`, the module Active Record makes of it, and each method in it gets `# @type self: ::Item::ActiveRecord_Associations_CollectionProxy & ::Model::ItemsAssociationExtension`, the proxy that extends the module, when every association that extends it holds one model. The block of a callback that Rails runs on an instance, such as `before_action do`, `before_save do`, `rescue_from KeyError do`, or `content_security_policy do |policy|`, in a class body or in a concern's `included do`, gets `# @type self: ::Klass`, or for a concern the one class that includes it, or else its self type with the concern, as `::ApplicationController & ::Concern`, so the block reaches the concern's private methods. sigfactory leaves a block as it is when no signature declares the name, when the line already ends with a comment, or when a method of `class_methods` or of an association is an endless `def`, which has no line of its own to say its self on. Steep reads the text sigfactory hands it; scarp reads files, so sigfactory runs it in a temporary folder that links to the app's files and holds the changed ones.

**Lambdas of controller macros.** Rails runs the `by:` and `with:` lambdas of `rate_limit`, the `if:` and `unless:` lambdas of `protect_from_forgery`, `content_security_policy`, and `allow_browser`, the `block:` lambda of `allow_browser`, and the block of `etag`, on the controller that takes the request, but the Rails signatures take them untyped, which leaves a lambda's self the class. sigfactory gives each controller its own `rate_limit`, `protect_from_forgery`, `content_security_policy`, `allow_browser`, and `etag`, whose lambdas and blocks take that controller as self, so `with: -> { redirect_to root_path }` is checked on the controller. A Symbol in their place is its own overload. A concern that one controller alone includes, such as one of `ApplicationController`, runs its `included` block and its methods on that controller, so such a lambda there reaches the controller's private methods and the concern's.

**Private constants.** A constant made private with `private_constant` is written as a plain constant, because RBS has no private constant. Ruby does not list one to the booted app, so sigfactory reads it from the file that defines it. Code in its own class can then use it, and Steep also lets code outside read it, which Ruby refuses.

**The default of a belongs_to.** Rails runs the lambda of `belongs_to :account, default: -> { board.account }` on the record. sigfactory gives the model's `belongs_to` an overload for that association whose `default:` lambda takes the model as self, so `board` is checked on the record.

**What Steep cannot follow.** Some Ruby that the skeletons describe exactly still draws a diagnostic, because Steep reads it another way. Steep counts a method defined in a block that sigfactory does not mark, such as one in the block of a scope, or an endless `def` in `class_methods do ... end` or in the block of an association, as a method of the class around the block. It types a lambda in a class body, such as a scope's body or `rescue_from ..., with: -> { ... }`, with the class as self. It refuses a splat, such as `new(*values)` or `new(**hash)`, into required parameters. The example app shows three of these. The last two lines come from the block of a scope in `Order`:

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
| Column names (`order`, `pluck`, `pick`, `select`, `group`, `calculate`, `maximum`) | a symbol for each column and alias | exact. A string is not checked |
| Writes past the writers (`update_columns`, `update_column`, `increment!`, `toggle!`) | a keyword or a symbol for each column. `increment` and `toggle` take any attribute | exact for columns. In the unreleased version, `update_column` and `update_columns` also accept `touch:` on Rails 8.1 and later. Its value is `untyped` |
| `in_batches` (unreleased) | on a model, relation or association proxy | without a block, returns a `BatchEnumerator`. With a block, yields a relation of the model for each batch |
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

# The contracts

Every contract of this folder, in the order the pipeline runs them, from the head words of each class.
`ruby verification/contracts/list.rb --index > verification/contracts/INDEX.md` writes this page, and a test holds the page to the heads: do not edit it.
[README.md](README.md) says how a contract is written.

## After the stage `scanned`

### typed_ids

A column that a model reads with an identifier class of TypedId is that identifier, and a collection's id reader is a list of them.

- Folder: [gems/activerecord/typed_ids](gems/activerecord/typed_ids/)
- Reads the signatures after: `scanned`
- Stands on activemodel: 2 lines of 1 file
- Stands on activerecord: 3 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Asks the application: `app/models/typed_id.rb`
- Takes for true: the identifier codec source matches the checked implementation
- Takes for true: integer storage and conventional association primary keys
- Takes for true: constructed identifier values use integer payloads
- Takes for true: no later attribute or association override
- Lean model: [TypedIds.lean](gems/activerecord/typed_ids/TypedIds.lean)

### money

An integer column that a model reads with Money::Type is a Money, and its sum, minimum, and maximum give a Money back.

- Folder: [gems/activerecord/money](gems/activerecord/money/)
- Reads the signatures after: `typed_ids`
- Stands on activemodel: 2 lines of 1 file
- Stands on activerecord: 6 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Asks the application: `app/models/money.rb`
- Takes for true: the money codec source matches the checked implementation
- Takes for true: integer payloads of cents
- Takes for true: standard ungrouped calculations and attribute dispatch
- Lean model: [Money.lean](gems/activerecord/money/Money.lean)

### sqlite_datetimes

A datetime column of a SQLite application reads as a Time, a TimeWithZone, or nil, with the epoch that was stored.

- Folder: [gems/activerecord/sqlite_datetimes](gems/activerecord/sqlite_datetimes/)
- Reads the signatures after: `money`
- Stands on activemodel: 2 lines of 1 file
- Stands on activerecord: 2 lines of 1 file
- Stands on activesupport: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Asks the application: `config/database.yml`
- Asks the application: `Gemfile.lock`
- Takes for true: standard SQLite datetime storage
- Takes for true: ordinary Rails datetime readers and supported assignments
- Takes for true: no untyped writes or custom codecs
- Lean model: [SqliteDatetimes.lean](gems/activerecord/sqlite_datetimes/SqliteDatetimes.lean)

### postgres_timestamps

A timestamp column of a Postgres application reads as a Time, a TimeWithZone, a Float for an infinity, or nil.

- Folder: [gems/activerecord/postgres_timestamps](gems/activerecord/postgres_timestamps/)
- Reads the signatures after: `sqlite_datetimes`
- Stands on activemodel: 2 lines of 1 file
- Stands on activerecord: 6 lines of 2 files
- Stands on activesupport: 2 lines of 1 file
- Conformance: runs on the target's own bundle
- Asks the application: `config/database.yml`
- Asks the application: `Gemfile.lock`
- Takes for true: standard Postgres timestamp storage
- Takes for true: ordinary Rails datetime readers and supported assignments
- Takes for true: no untyped writes or custom codecs
- Lean model: [PostgresTimestamps.lean](gems/activerecord/postgres_timestamps/PostgresTimestamps.lean)

### association_extensions

A has_many collection that a module extends, by `extend:` or by a block, gives the collection with the module, and the module has the methods its body defines with the types they return.

- Folder: [gems/activerecord/association_extensions](gems/activerecord/association_extensions/)
- Reads the signatures after: `postgres_timestamps`
- Stands on activerecord: 6 lines of 4 files
- Conformance: runs on the gems that the conformances share
- Takes for true: No other code redefines the extension's methods or extends the collection again
- Takes for true: The application's money type sums to itself, and to 0 on a relation that holds no row (the money stage)
- Lean model: [AssociationExtensions.lean](gems/activerecord/association_extensions/AssociationExtensions.lean)

### singular_associations

A has_one with no options but a literal class name, and no scope but an order by literal columns, reads the first record of the other model that holds the owner's key, or nil.

- Folder: [gems/activerecord/singular_associations](gems/activerecord/singular_associations/)
- Reads the signatures after: `association_extensions`
- Stands on activerecord: 6 lines of 4 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Conventional constant resolution and foreign keys
- Takes for true: Standard association dispatch
- Takes for true: Database scope ordering with no additional order for ties
- Lean model: [SingularAssociations.lean](gems/activerecord/singular_associations/SingularAssociations.lean)

### through_associations

A has_many through two direct has_many collections reads the target's rows that the owner's bridge rows hold, refuses create!, and deletes what a query of it selects.

- Folder: [gems/activerecord/through_associations](gems/activerecord/through_associations/)
- Reads the signatures after: `singular_associations`
- Stands on activerecord: 7 lines of 3 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Conventional inflection and foreign keys
- Takes for true: Direct, unambiguous source and intermediate associations
- Takes for true: Ordinary Active Record query and association dispatch
- Lean model: [ThroughAssociations.lean](gems/activerecord/through_associations/ThroughAssociations.lean)

### polymorphic_associations

A polymorphic belongs_to over an integer key and a string type column reads some record or nil, and its inverse has_many reads the records that carry the owner's tag and id, unless the owner's id is not an integer.

- Folder: [gems/activerecord/polymorphic_associations](gems/activerecord/polymorphic_associations/)
- Reads the signatures after: `through_associations`
- Stands on activerecord: 6 lines of 3 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record class resolution, keys and model construction
- Takes for true: Stored type and ID jointly identify an inverse association
- Lean model: [PolymorphicAssociations.lean](gems/activerecord/polymorphic_associations/PolymorphicAssociations.lean)

## After the stage `tests`

### assertions

The assertions of Minitest and Active Support that return true, the setup and test blocks of ActiveSupport::TestCase, and the application's test classes on the Rails base test cases.

- Folder: [gems/activesupport/assertions](gems/activesupport/assertions/)
- Reads the signatures after: `tests`
- Stands on minitest: 0 lines of 2 files
- Stands on activesupport: 2 lines of 4 files
- Stands on actionpack: 0 lines of 1 file
- Its part `action_controller` stands on actionpack: 0 lines of 1 file
- Its part `active_job` stands on activejob: 0 lines of 1 file
- Its part `action_mailer` stands on actionmailer: 0 lines of 1 file
- Its part `action_view` stands on actionview: 0 lines of 1 file
- Its part `system_test` stands on actionpack: 0 lines of 1 file
- Its part `action_cable` stands on actioncable: 0 lines of 1 file
- Reads from the locked code on each run: the assertions of Minitest whose body ends in true or in a tail call to one that does, read from the locked bodies
- Reads from the locked code on each run: the assertions of Active Support that end the same way, and its plain aliases of them, read from the locked bodies
- Reads from the locked code on each run: that ActiveSupport::TestCase is a Minitest::Test that extends Declarative, includes Testing::Assertions, and prepends SetupAndTeardown, read from the locked class body
- Reads from the locked code on each run: that Minitest::Test includes Minitest::Assertions, read from the locked class body
- Reads from the locked code on each run: that ActionDispatch::IntegrationTest and each Rails base test case the application uses descend from ActiveSupport::TestCase, read from the locked class declarations
- Conformance: runs on gems installed from the locked archives
- Takes for true: Standard Rails testing mixins and callbacks
- Takes for true: Spec guard permits test registration
- Takes for true: No assertion overrides or nonlocal exits
- Takes for true: Only normal return values
- Lean model: [Assertions.lean](gems/activesupport/assertions/Assertions.lean)

### assertion_calls

The match and collection assertions of a test: assert_match, assert_empty, assert_includes, and assert_no_match.

- Folder: [gems/minitest/assertion_calls](gems/minitest/assertion_calls/)
- Reads the signatures after: `assertions`
- Stands on minitest: 7 lines of 1 file
- Stands on activesupport: 1 line of 1 file
- Conformance: runs on gems installed from the locked archives
- Lean model: [AssertionCalls.lean](gems/minitest/assertion_calls/AssertionCalls.lean)

### cable_assertions

The broadcast assertions of Action Cable's test helper, and ActionCable::TestCase that includes them.

- Folder: [gems/actioncable/cable_assertions](gems/actioncable/cable_assertions/)
- Reads the signatures after: `assertion_calls`
- Stands on minitest: 1 line of 1 file
- Stands on actioncable: 12 lines of 3 files
- Conformance: runs on gems installed from the locked archives
- Lean model: [CableAssertions.lean](gems/actioncable/cable_assertions/CableAssertions.lean)

### turbo_test_helper

Turbo's engine makes ActiveSupport::TestCase include the broadcast assertions of ActionCable::TestHelper.

- Folder: [gems/turbo-rails/turbo_test_helper](gems/turbo-rails/turbo_test_helper/)
- Reads the signatures after: `cable_assertions`
- Stands on minitest: 1 line of 1 file
- Stands on actioncable: 1 line of 1 file
- Stands on activesupport: 0 lines of 1 file
- Stands on turbo-rails: 0 lines of 3 files
- Reads from the locked code on each run: that ActiveSupport::TestCase runs the load hooks named active_support_test_case on itself, read from the locked class body
- Reads from the locked code on each run: that Turbo's engine includes Turbo::Broadcastable::TestHelper in one place: in an initializer, in the load hook of Action Cable, in the load hook of the test case, where Active Job is defined, and on no other condition, read from the locked engine
- Reads from the locked code on each run: that Turbo::Broadcastable::TestHelper is a concern that includes ActionCable::TestHelper in the class that includes it, read from the locked module
- Conformance: runs on gems installed from the locked archives
- Takes for true: the test suite loads Active Job, as Rails does, so the engine runs the include
- Takes for true: the test process loads Action Cable's server class before a test runs, as drawing the routes of an application that mounts the cable does
- Lean model: [TurboTestHelper.lean](gems/turbo-rails/turbo_test_helper/TurboTestHelper.lean)
- Its certificate also uses the model of: `cable_assertions`

## After the stage `testing`

### flow

Single-key finders and literal fixture access in tests: find_by gives the model or nil, find_by! and a fixture label the model, and a setup that assigns one of them once types its instance variable.

- Folder: [gems/activerecord/flow](gems/activerecord/flow/)
- Reads the signatures after: `testing`
- Stands on activerecord: 9 lines of 4 files
- Conformance: runs on the gems that the conformances share
- Asks the application: `test/fixtures/**/*.yml`
- Takes for true: Standard Rails finders and fixture naming
- Takes for true: Inline ERB values preserve YAML structure
- Takes for true: Test body follows successful setup with no intervening writes
- Lean model: [Flow.lean](gems/activerecord/flow/Flow.lean)

### updates

update and update! with a keyword set that the source uses and one model supports take those keywords with the column types and give the save's status; Time.current gives a Time or a TimeWithZone.

- Folder: [gems/activerecord/updates](gems/activerecord/updates/)
- Reads the signatures after: `flow`
- Stands on activerecord: 6 lines of 2 files
- Stands on activesupport: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: The syntax identifies keyword sets only, not the actual receiver
- Takes for true: Standard setters, validated primitive inputs and ordinary Rails save behavior
- Takes for true: No enclosing transaction or application overrides
- Lean model: [Updates.lean](gems/activerecord/updates/Updates.lean)

### predicates

A one-line model method that compares a foreign key of a has_many item with the id of its one parameter takes the record that key belongs to, and gives bool, or the item's reader type.

- Folder: [shapes/predicates](shapes/predicates/), a rule about the shape of any application's code
- Reads the signatures after: `updates`
- Conformance: none
- Takes for true: the item's foreign key column and the target's id column hold values of the one type that the schema gives both
- Takes for true: a foreign-key comparison gives a candidate parameter class, not the one class a caller passes at run time
- Lean model: [Predicates.lean](shapes/predicates/Predicates.lean)

### actions

In an action that a before_action with literal only or except selectors runs before, the instance variable that its private finder sets holds the model; where the callback does not run, or the finder may give nil, it may be nil.

- Folder: [gems/actionpack/actions](gems/actionpack/actions/)
- Reads the signatures after: `predicates`
- Stands on actionpack: 5 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: fresh Rails dispatch, no direct action calls
- Takes for true: no overrides, inherited or dynamic writes or filter changes
- Takes for true: standard finder and callback semantics
- Lean model: [Actions.lean](gems/actionpack/actions/Actions.lean)

### effects

A model method ending in true after false exits returns bool, and one ending in a Turbo broadcast of self returns the subscribers or nil where the test adapter is Action Cable's.

- Folder: [shapes/effects](shapes/effects/), a rule about the shape of any application's code
- Reads the signatures after: `actions`
- Its part `cable` stands on turbo-rails: 6 lines of 2 files
- Its part `cable` stands on actioncable: 11 lines of 5 files
- Conformance: runs on the gems that the conformances share
- Asks the application: `config/cable.yml`
- Takes for true: test adapter and ordinary Turbo, Action Cable and notification dispatch
- Takes for true: no overrides, nonlocal control transfers or dynamic redefinition
- Takes for true: test input classes are hypotheses, not exhaustive domains
- Lean model: [Effects.lean](shapes/effects/Effects.lean)

### scalars

String#blank? gives a bool, String#[] at offset zero with a literal length the application uses gives a String, and Integer#clamp with integer or nil bounds gives an Integer.

- Folder: [gems/activesupport/scalars](gems/activesupport/scalars/)
- Reads the signatures after: `effects`
- Its part `blank` stands on activesupport: 3 lines of 1 file
- Reads from the locked code on each run: that String#blank? is `empty? || <a match? on a pattern>`, read from the locked method
- Conformance: runs on the gems that the conformances share
- Takes for true: ordinary CRuby String#[] and Integer#clamp
- Takes for true: standard Active Support String extension loaded
- Lean model: [Scalars.lean](gems/activesupport/scalars/Scalars.lean)

### constants

A constant of a model bound to a literal, or to a frozen array or hash of one kind of literal, is declared with that type.

- Folder: [shapes/constants](shapes/constants/), a rule about the shape of any application's code
- Reads the signatures after: `scalars`
- Conformance: runs on the gems that the conformances share
- Takes for true: ordinary literal and freeze behavior
- Takes for true: no dynamic namespace writes or monkey patches
- Takes for true: container contents have nominal element types, without fixed lengths or values
- Lean model: [Constants.lean](shapes/constants/Constants.lean)

### objects

A plain class whose constructor sets its instance variables at once from a private helper's tuple: the constructor takes an array, and each reader gives its slot's type.

- Folder: [shapes/objects](shapes/objects/), a rule about the shape of any application's code
- Reads the signatures after: `constants`
- Conformance: runs on the gems that the conformances share
- Takes for true: Ruby's parallel assignment and method dispatch work as CRuby's do
- Takes for true: no code outside the class sets the instance variables that its readers read
- Lean model: [Objects.lean](shapes/objects/Objects.lean)

### numeric_parsers

A private method that a helper maps each String of its input through, and that gives a literal Float, to_f, or nil, takes a String and gives a Float or nil.

- Folder: [shapes/numeric_parsers](shapes/numeric_parsers/), a rule about the shape of any application's code
- Reads the signatures after: `objects`
- Conformance: runs on the gems that the conformances share
- Takes for true: ordinary String comparison, match? and to_f
- Takes for true: the constructor input hypothesis applies to the private helper
- Lean model: [NumericParsers.lean](shapes/numeric_parsers/NumericParsers.lean)

### strong_parameters

A controller reads params, a raw value with [], and a scalar or selected fields with expect.

- Folder: [gems/actionpack/strong_parameters](gems/actionpack/strong_parameters/)
- Reads the signatures after: `numeric_parsers`
- Stands on actionpack: 5 lines of 3 files
- Stands on activesupport: 2 lines of 1 file
- Stands on rack-test: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: request values are standard parsed HTTP parameters or permitted scalar objects
- Takes for true: no custom parameter parser, forced parameter replacement, or overriding dispatch
- Lean model: [StrongParameters.lean](gems/actionpack/strong_parameters/StrongParameters.lean)

### devise_controllers

Devise's controllers with the superclass the application sets, and sign_in_and_redirect on every controller.

- Folder: [gems/devise/devise_controllers](gems/devise/devise_controllers/)
- Reads the signatures after: `strong_parameters`
- Stands on devise: 5 lines of 5 files
- Reads from the locked code on each run: that DeviseController inherits the class that Devise.parent_controller names, read from the locked class line
- Reads from the locked code on each run: that Devise::OmniauthCallbacksController inherits DeviseController, read from the locked class line
- Reads from the locked code on each run: that Devise's engine calls Devise.include_helpers(Devise::Controllers) in an initializer on no condition, read from the locked engine
- Conformance: runs on the application of the run, booted in its test environment
- Takes for true: no file of the application defines DeviseController or Devise::OmniauthCallbacksController again
- Takes for true: Devise.parent_controller does not change after the application boots
- Lean model: [DeviseControllers.lean](gems/devise/devise_controllers/DeviseControllers.lean)

### page_caching

The page cache adds a directory reader to controllers and a class method to cache a page.

- Folder: [gems/actionpack-page_caching/page_caching](gems/actionpack-page_caching/page_caching/)
- Reads the signatures after: `strong_parameters`
- Stands on actionpack: 0 lines of 1 file
- Stands on actionpack-page_caching: 0 lines of 2 files
- Reads from the locked code on each run: the public class and instance methods and their positional parameters from the locked controller after loading the page cache
- Conformance: runs on gems installed from the locked archives
- Takes for true: the application loads the page cache extension on ActionController::Base and does not replace its methods
- Lean model: [PageCaching.lean](gems/actionpack-page_caching/page_caching/PageCaching.lean)

### routes

Named route helpers: each _path helper of the application's routes, with its path keys, its format, and its query keys.

- Folder: [gems/actionpack/routes](gems/actionpack/routes/)
- Reads the signatures after: `strong_parameters`
- Stands on actionpack: 5 lines of 2 files
- Its part `default_parameter` stands on activerecord: 5 lines of 1 file
- Its part `test_case_routes` stands on actionpack: 3 lines of 1 file
- Its part `test_case_routes` stands on railties: 2 lines of 1 file
- Its part `system_test_routes` stands on actionpack: 5 lines of 2 files
- Its part `view_routes` stands on actionview: 3 lines of 1 file
- Conformance: runs on the application of the run, booted in its test environment
- Asks the application: `config/routes.rb`
- Asks the application: `{app/controllers,test}/**/*.rb`
- Takes for true: standard Rails inflector and draw context
- Takes for true: controller receives the app's routes
- Takes for true: standard path helper options on normal return
- Takes for true: no custom helper replacement
- Takes for true: no gem replaces Active Record's to_param, where the default to_param is typed
- Takes for true: a controller test names the controller it tests, where a controller test reaches the routes
- Takes for true: a system test's routes are the app's, where a system test reaches the routes
- Lean model: [Routes.lean](gems/actionpack/routes/Routes.lean)

### integration

An integration test's get, post, assert_response, and assert_select, and the path helpers of the application's routes.

- Folder: [gems/actionpack/integration](gems/actionpack/integration/)
- Reads the signatures after: `routes`
- Stands on actionpack: 20 lines of 3 files
- Stands on rails-dom-testing: 20 lines of 3 files
- Stands on rack-test: 2 lines of 1 file
- Stands on rack: 3 lines of 2 files
- Reads from the locked code on each run: the keywords of ActionDispatch::Integration::Session#process, read from the locked method
- Conformance: runs on the target's own bundle
- Takes for true: standard Rails integration session and response assertions
- Takes for true: the Rack application exposes the app's RouteSet
- Takes for true: normal returns for standard request values and ordinary CSS selectors
- Lean model: [Integration.lean](gems/actionpack/integration/Integration.lean)
- Its certificate also uses the model of: `routes`

### route_parameters

A read of params[:key] in a controller: a String where every route that reaches it gives :key as a required path segment.

- Folder: [gems/actionpack/route_parameters](gems/actionpack/route_parameters/)
- Reads the signatures after: `routes`
- Stands on actionpack: 12 lines of 4 files
- Conformance: runs on the application of the run, booted in its test environment
- Asks the application: `app/{views,helpers}/**/*.*`
- Takes for true: a library calls a method of a controller by name only where one of its own modules or classes defines that name
- Takes for true: a controller of a gem that inherits a controller of the application defines the actions its routes name
- Takes for true: a Rack application mounted in the routes that is no engine runs no controller of the application
- Takes for true: no code outside the controllers, their views, and the modules the controllers include writes the parameters of a request
- Lean model: [RouteParameters.lean](gems/actionpack/route_parameters/RouteParameters.lean)

### controller_tests

The request helpers of ActionController::TestCase: get, post, patch, put, delete, and head take the keywords of process but method.

- Folder: [gems/actionpack/controller_tests](gems/actionpack/controller_tests/)
- Reads the signatures after: `integration`
- Stands on actionpack: 16 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: standard Rails controller test case
- Takes for true: normal returns for standard request values
- Lean model: [ControllerTests.lean](gems/actionpack/controller_tests/ControllerTests.lean)

### integration_readers

A class that includes the integration runner answers requests and reads through its current session.

- Folder: [gems/actionpack/integration_readers](gems/actionpack/integration_readers/)
- Reads the signatures after: `integration`
- Stands on actionpack: 4 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: a class that includes the runner does not intercept the forwarded names before it
- Lean model: [IntegrationReaders.lean](gems/actionpack/integration_readers/IntegrationReaders.lean)

### cookies

Request cookies and cookie jars: the parsed header gives a String or nil, a controller's cookies are the request's jar, and permanent, signed, and encrypted give their jars.

- Folder: [gems/actionpack/cookies](gems/actionpack/cookies/)
- Reads the signatures after: `controller_tests`
- Stands on actionpack: 21 lines of 5 files
- Stands on rack: 5 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: standard Rails request and cookie dispatch
- Takes for true: Rack cookie cache derives from an HTTP header
- Takes for true: no middleware or application replacement of Rack's parsed cookie cache
- Lean model: [Cookies.lean](gems/actionpack/cookies/Cookies.lean)

### cookie_writers

SecureRandom.hex gives a String, and the signed cookies a controller fills with it.

- Folder: [gems/securerandom/cookie_writers](gems/securerandom/cookie_writers/)
- Reads the signatures after: `cookies`
- Stands on securerandom: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Lean model: [CookieWriters.lean](gems/securerandom/cookie_writers/CookieWriters.lean)

### flash_and_session

A controller's flash and session inside a request: flash is the request's FlashHash and flash.now its FlashNow, the session is the request's Session or a controller test's TestSession, each answering reads, writes, delete, keys, and fetch by a String or Symbol key, and a value read from either is untyped.

- Folder: [gems/actionpack/flash_and_session](gems/actionpack/flash_and_session/)
- Reads the signatures after: `cookies`
- Stands on actionpack: 27 lines of 7 files
- Stands on actionview: 0 lines of 1 file
- Stands on rack: 1 line of 1 file
- Stands on activesupport: 2 lines of 2 files
- Stands on rack-session: 3 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: standard Rails request dispatch: the controller runs inside a request
- Takes for true: no middleware or application code replaces the session object with one of another class
- Lean model: [FlashAndSession.lean](gems/actionpack/flash_and_session/FlashAndSession.lean)

### delegations

A delegate line of the application: each method it names calls the same name once on the target with the same arguments and block and returns what it returns; with allow_nil it returns nil for a nil target, without it it raises, unless nil answers the name itself.

- Folder: [gems/activesupport/delegations](gems/activesupport/delegations/)
- Reads the signatures after: `flash_and_session`
- Stands on activesupport: 2 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: no file of the application defines a method of the same name on the class again after the delegate line
- Lean model: [Delegations.lean](gems/activesupport/delegations/Delegations.lean)

### helper_methods

A controller's helper method: helper_method writes into the controller's HelperMethods module a def of each name that calls the controller's method of the name with the same arguments and block, and returns what it returns.

- Folder: [gems/actionpack/helper_methods](gems/actionpack/helper_methods/)
- Reads the signatures after: `flash_and_session`
- Stands on actionpack: 3 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: a controller's HelperMethods module is mixed only into the views of that controller and its subclasses
- Takes for true: no file of the application defines a method of the same name on the HelperMethods module again
- Lean model: [HelperMethods.lean](gems/actionpack/helper_methods/HelperMethods.lean)

### model_errors

A model's errors: ActiveModel::Validations#errors gives the record's ActiveModel::Errors, never nil.

- Folder: [gems/activemodel/model_errors](gems/activemodel/model_errors/)
- Reads the signatures after: `flash_and_session`
- Stands on activemodel: 3 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: no gem writes a record's @errors; the gem withholds the type where a checked file of the application writes it on an object that is not plain
- Lean model: [ModelErrors.lean](gems/activemodel/model_errors/ModelErrors.lean)

### redirects

redirect_to in a controller: a string, a named route, or URL options, a status, and the flash keys Rails adds, returning the status.

- Folder: [gems/actionpack/redirects](gems/actionpack/redirects/)
- Reads the signatures after: `cookie_writers`
- Stands on actionpack: 35 lines of 8 files
- Stands on activesupport: 3 lines of 2 files
- Stands on rack: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: ordinary controller response state and Rails redirect dispatch
- Takes for true: only the flash types Rails adds
- Lean model: [Redirects.lean](gems/actionpack/redirects/Redirects.lean)

### request_and_response

The request and the response of a controller inside a request: env is the Rack env hash, xhr? a bool, path and fullpath Strings, user_agent and each header untyped, and the response's headers a Rack::Headers.

- Folder: [gems/actionpack/request_and_response](gems/actionpack/request_and_response/)
- Reads the signatures after: `flash_and_session`
- Stands on actionpack: 13 lines of 4 files
- Stands on rack: 8 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: standard Rails request dispatch: the controller runs inside a request
- Takes for true: the response's headers are Rack's Headers, as on Rack 3
- Lean model: [RequestAndResponse.lean](gems/actionpack/request_and_response/RequestAndResponse.lean)

### current_attributes

A subclass of ActiveSupport::CurrentAttributes answers each public instance method that it defines or mixes in on the class: the class method calls the method of the same name once on the class's instance, with the same arguments and block, and returns what it returns. An attribute's reader and writer are not part of it.

- Folder: [gems/activesupport/current_attributes](gems/activesupport/current_attributes/)
- Reads the signatures after: `delegations`
- Stands on activesupport: 4 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: no file of the application defines a class method of the same name on the subclass, which Rails would keep
- Lean model: [CurrentAttributes.lean](gems/activesupport/current_attributes/CurrentAttributes.lean)

### error_add

ActiveModel::Errors#add gives the ActiveModel::Error it appended.

- Folder: [gems/activemodel/error_add](gems/activemodel/error_add/)
- Reads the signatures after: `model_errors`
- Stands on activemodel: 4 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: no code of the app reopens ActiveModel::Errors to define add; the gem withholds the type where the booted app shows another def
- Lean model: [ErrorAdd.lean](gems/activemodel/error_add/ErrorAdd.lean)

### mailbox_mail

The mail of a mailbox: inbound_email is the ActionMailbox::InboundEmail the mailbox was made with, and mail the Mail::Message parsed from its source.

- Folder: [gems/actionmailbox/mailbox_mail](gems/actionmailbox/mailbox_mail/)
- Reads the signatures after: `request_and_response`
- Stands on actionmailbox: 3 lines of 3 files
- Stands on mail: 1 line of 1 file
- Stands on activesupport: 2 lines of 2 files
- Conformance: runs on gems installed from the locked archives
- Takes for true: Action Mailbox makes each mailbox with the inbound email it routes
- Takes for true: no file of the application defines mail or inbound_email again on a mailbox or an inbound email
- Lean model: [MailboxMail.lean](gems/actionmailbox/mailbox_mail/MailboxMail.lean)

### redirect_assertions

assert_redirected_to in an integration test: a string or a pattern and a status, returning true.

- Folder: [gems/actionpack/redirect_assertions](gems/actionpack/redirect_assertions/)
- Reads the signatures after: `redirects`
- Stands on actionpack: 4 lines of 1 file
- Stands on rack: 1 line of 1 file
- Stands on minitest: 4 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: standard response assertions after a request
- Lean model: [RedirectAssertions.lean](gems/actionpack/redirect_assertions/RedirectAssertions.lean)

### delegated_types

The readers delegated_type makes for each listed class: <singular>? is a bool, and <singular> is the delegate when the type column names that class and nil when it does not.

- Folder: [gems/activerecord/delegated_types](gems/activerecord/delegated_types/)
- Reads the signatures after: `mailbox_mail`
- Stands on activerecord: 12 lines of 3 files
- Conformance: runs on the gems that the conformances share
- Takes for true: no file of the application defines <role> or <role>_type again on a model with delegated_type
- Takes for true: no model with delegated_type sets store_full_class_name to false
- Lean model: [DelegatedTypes.lean](gems/activerecord/delegated_types/DelegatedTypes.lean)

### mailer_mail

The mail of a mailer action: message is the Mail::Message the mailer made with Mail.new, and mail fills it and gives it.

- Folder: [gems/actionmailer/mailer_mail](gems/actionmailer/mailer_mail/)
- Reads the signatures after: `mailbox_mail`
- Stands on actionmailer: 1 line of 1 file
- Stands on mail: 2 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: a mailer's mail and message are read inside its action, while process runs it
- Takes for true: no file of the application defines mail or message again on a mailer
- Lean model: [MailerMail.lean](gems/actionmailer/mailer_mail/MailerMail.lean)

### fixture_readers

The reader of each fixture set that `fixtures :all` names: with a fixture's name it gives that record of the set's model, with none or several names an Array of them.

- Folder: [gems/activerecord/fixture_readers](gems/activerecord/fixture_readers/)
- Reads the signatures after: `delegated_types`
- Stands on activerecord: 14 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: no code of the app defines method_missing on a test class ahead of TestFixtures
- Lean model: [FixtureReaders.lean](gems/activerecord/fixture_readers/FixtureReaders.lean)

### mailer_actions

A missing class method named by action_methods builds a delivery for the instance action.

- Folder: [gems/actionmailer/mailer_actions](gems/actionmailer/mailer_actions/)
- Reads the signatures after: `mailer_mail`
- Stands on actionmailer: 5 lines of 2 files
- Stands on actionpack: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: The mailer keeps Rails dispatch and its view paths after boot
- Lean model: [MailerActions.lean](gems/actionmailer/mailer_actions/MailerActions.lean)

### definitions

FactoryBot's definition files: the self of the blocks of define, factory, trait, transient, initialize_with, and the callbacks, and each name the definition proxy answers in method_missing, which declares an attribute or an association and refuses any other argument.

- Folder: [gems/factory_bot/definitions](gems/factory_bot/definitions/)
- Reads the signatures after: `fixture_readers`
- Stands on factory_bot: 35 lines of 9 files
- Stands on activesupport: 2 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: no code of the app defines a method on FactoryBot::DefinitionProxy, FactoryBot::Syntax::Default::DSL, or FactoryBot::Evaluator; a name the booted app defines on the proxy is left out, and the gem withholds a type where the app holds another def
- Lean model: [Definitions.lean](gems/factory_bot/definitions/Definitions.lean)

### strategies

FactoryBot's build, create, and build_stubbed with the name of a factory: a record of the factory's build class, saved by create where the factory keeps FactoryBot's own constructor, to_create, and no callback after the save, for the call with traits only where no trait changes them.

- Folder: [gems/factory_bot/strategies](gems/factory_bot/strategies/)
- Reads the signatures after: `definitions`
- Stands on factory_bot: 28 lines of 12 files
- Stands on activerecord: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: the factories, traits, and strategies the booted app holds are the ones the tests run with: no test file calls FactoryBot.modify, FactoryBot.reload, or register_strategy, or defines a factory outside the definition files
- Takes for true: no class of the tests defines build, create, or build_stubbed ahead of FactoryBot::Syntax::Methods
- Lean model: [Strategies.lean](gems/factory_bot/strategies/Strategies.lean)

## After the stage `routed`

### controller_responses

A controller's head gives true, and a private wrapper whose respond_to arms each end in head or a redirect to a plain path gives the union of what its arms give.

- Folder: [gems/actionpack/controller_responses](gems/actionpack/controller_responses/)
- Reads the signatures after: `routed`
- Stands on actionpack: 27 lines of 6 files
- Its part `turbo` stands on turbo-rails: 1 line of 1 file, which the conformance does not load
- Conformance: runs on the gems that the conformances share
- Takes for true: standard Rails controller and MIME dispatch
- Takes for true: archived MIME registrations are active
- Takes for true: no dynamic overrides of head, redirect_to or respond_to
- Takes for true: only normal return values
- Lean model: [ControllerResponses.lean](gems/actionpack/controller_responses/ControllerResponses.lean)

### action_callbacks

A before action runs on the controller. A page cache wrapper can pass its own condition to the after action.

- Folder: [gems/actionpack/action_callbacks](gems/actionpack/action_callbacks/)
- Reads the signatures after: `controller_responses`
- Stands on actionpack: 0 lines of 1 file
- Stands on activesupport: 0 lines of 1 file
- Reads from the locked code on each run: the receiver of a before action from a request on a fresh controller and the condition from the page cache observation
- Conformance: runs on gems installed from the locked archives
- Takes for true: the application keeps the Rails callbacks, Kernel proc and the page cache methods in place
- Lean model: [ActionCallbacks.lean](gems/actionpack/action_callbacks/ActionCallbacks.lean)

### controller_results

A controller's redirect_to and redirect_back_or_to give the Integer status they set, and head gives true.

- Folder: [gems/actionpack/controller_results](gems/actionpack/controller_results/)
- Reads the signatures after: `controller_responses`
- Stands on actionpack: 12 lines of 4 files
- Stands on rack: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: no module of the app or a gem defines redirect_to, head, or _extract_redirect_to_status ahead of Action Pack's in a controller; the gem withholds the type where the booted app shows one
- Lean model: [ControllerResults.lean](gems/actionpack/controller_results/ControllerResults.lean)

### controller_renders

A controller's render gives the String body it set when it passes only template options and String values for plain:, html:, and body:, in an app whose templates end with their buffer; any other render is untyped.

- Folder: [gems/actionpack/controller_renders](gems/actionpack/controller_renders/)
- Reads the signatures after: `controller_results`
- Stands on actionpack: 8 lines of 5 files
- Stands on actionview: 6 lines of 6 files
- Conformance: runs on the gems that the conformances share
- Takes for true: no module defines render ahead of Action Pack's in a controller where the booted app cannot see it
- Takes for true: no helper a template calls replaces the view's buffer without putting it back, and no controller adds a view path after the app booted
- Lean model: [ControllerRenders.lean](gems/actionpack/controller_renders/ControllerRenders.lean)

### rate_limit

rate_limit on a controller: a cache key from the scope, name, and by identity, an increment, and TooManyRequests when the count exceeds to; by: and with: run on the controller.

- Folder: [gems/actionpack/rate_limit](gems/actionpack/rate_limit/)
- Reads the signatures after: `action_callbacks`
- Stands on actionpack: 7 lines of 1 file
- Stands on activesupport: 2 lines of 2 files
- Conformance: runs on gems installed from the locked archives
- Takes for true: ordinary controller request and cache dispatch
- Takes for true: no application replacement of rate_limit or rate_limiting
- Lean model: [RateLimit.lean](gems/actionpack/rate_limit/RateLimit.lean)

## After the stage `model_keys`

### attribute_aliases

A model's alias_attribute of a string or text column: the alias is a key of create!, where, and pluck with the column's types, and its reader and writer are the column's.

- Folder: [gems/activerecord/attribute_aliases](gems/activerecord/attribute_aliases/)
- Reads the signatures after: `model_keys`
- Stands on activerecord: 4 lines of 2 files
- Stands on activemodel: 2 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record attribute methods and alias lookup
- Takes for true: Direct aliases of physical string or text columns without later overrides
- Lean model: [AttributeAliases.lean](gems/activerecord/attribute_aliases/AttributeAliases.lean)

### plucked_columns

pluck of a NOT NULL integer, string, text, boolean, or datetime column on the class or on a relation gives a value for each row; on a collection it can give nil for a record built and not saved.

- Folder: [gems/activerecord/plucked_columns](gems/activerecord/plucked_columns/)
- Reads the signatures after: `model_keys`
- Stands on activerecord: 5 lines of 2 files
- Stands on activemodel: 8 lines of 4 files
- Its part `datetime` stands on activemodel: 1 line of 1 file
- Its part `datetime` stands on activerecord: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: Each stored value is one that the column's own type wrote: a row that other SQL wrote can hold a value that the type reads as nil
- Takes for true: The code does not assign nil to a column of a record in a loaded relation before it plucks the relation
- Lean model: [PluckedColumns.lean](gems/activerecord/plucked_columns/PluckedColumns.lean)

### subqueries

A relation is a value of any where key, column or belongs_to, and is read as a subquery; a relation of a model with the implicit id needs no select.

- Folder: [gems/activerecord/subqueries](gems/activerecord/subqueries/)
- Reads the signatures after: `model_keys`
- Stands on activerecord: 5 lines of 4 files
- Conformance: runs on the gems that the conformances share
- Takes for true: No code registers another predicate handler for a relation
- Takes for true: A model whose table has the implicit id column does not set another primary key outside its class body
- Lean model: [Subqueries.lean](gems/activerecord/subqueries/Subqueries.lean)

### integer_keys

The implicit integer id of a model takes a String where it takes an Integer: Active Record serializes it through the key's type, a numeric String to its to_i and any other String to no row, so the result is the record an Integer gives, or none.

- Folder: [gems/activerecord/integer_keys](gems/activerecord/integer_keys/)
- Reads the signatures after: `subqueries`
- Stands on activemodel: 3 lines of 2 files
- Stands on activerecord: 20 lines of 9 files
- Conformance: runs on the gems that the conformances share
- Takes for true: A model with the implicit id column does not set another primary key or another type for id outside its class body
- Lean model: [IntegerKeys.lean](gems/activerecord/integer_keys/IntegerKeys.lean)

## After the stage `model_members`

### association_macros

A model's has_many, has_one, belongs_to, and has_and_belongs_to_many take each typed declaration with its scope lambda on the target's query, its options, and its block's extension, and keep the library's untyped call for every other declaration.

- Folder: [gems/activerecord/association_macros](gems/activerecord/association_macros/)
- Reads the signatures after: `model_members`
- Conformance: runs on the gems that the conformances share
- Takes for true: The association builders take the options the association contract recognized
- Takes for true: A class body declares its associations with literal names
- Lean model: [AssociationMacros.lean](gems/activerecord/association_macros/AssociationMacros.lean)

### construction

Model.new takes one create_attributes hash and yields the new record when the model keeps its constructor and its writers are known.

- Folder: [gems/activerecord/construction](gems/activerecord/construction/)
- Reads the signatures after: `model_members`
- Stands on activerecord: 5 lines of 2 files
- Stands on activemodel: 8 lines of 3 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary model construction without later overrides or custom dispatch
- Lean model: [Construction.lean](gems/activerecord/construction/Construction.lean)

### enum_members

An enum over a string or integer column reads one of its labels or nil, and takes a label, its symbol, a stored code, or nil.

- Folder: [gems/activerecord/enum_members](gems/activerecord/enum_members/)
- Reads the signatures after: `model_members`
- Stands on activerecord: 6 lines of 1 file
- Stands on activemodel: 3 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record enum declarations with no custom attribute type on the column
- Lean model: [EnumMembers.lean](gems/activerecord/enum_members/EnumMembers.lean)

### joined_relations

joins, left_joins, and includes by association name keep the model's query, except a left join on a resolved association, which gives the relation after a left join, where the other table's id may be nil; a collection takes the class's joins and the other query methods untyped where the conformance saw them.

- Folder: [gems/activerecord/joined_relations](gems/activerecord/joined_relations/)
- Reads the signatures after: `model_members`
- Stands on activerecord: 5 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record joins and preloading, with no custom joins on the relation
- Takes for true: A model that defines joins on its class keeps its own
- Lean model: [JoinedRelations.lean](gems/activerecord/joined_relations/JoinedRelations.lean)

### order_columns

order takes the model's columns as Symbols, a hash of columns to a direction, an Arel.sql literal, or a plain String naming a column with a direction, and gives the relation; last gives a record or nil, and last(n) an Array of records.

- Folder: [gems/activerecord/order_columns](gems/activerecord/order_columns/)
- Reads the signatures after: `model_members`
- Its part `finders` stands on activerecord: 14 lines of 6 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record ordering and last, with no custom order or last on the relation
- Takes for true: A model that defines order or last on its class keeps its own
- Lean model: [OrderColumns.lean](gems/activerecord/order_columns/OrderColumns.lean)

### query_conditions

A model's create! takes its create record or an Array of them, and where and where.not take its query record, whose keys take the values Active Record reads for each column and belongs_to, a SQL fragment, or other tables' conditions; none gives an empty query for the same model, and the relation answers dup with a copy of its own type and answers exists?, count, limit, destroy_all, or, first!, last!, take!, first, which gives a record or nil, or an Array of records for a count, and find_signed, which gives a record or nil.

- Folder: [gems/activerecord/query_conditions](gems/activerecord/query_conditions/)
- Reads the signatures after: `model_members`
- Stands on activerecord: 49 lines of 12 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record conditions and creation, with no custom none, where, create!, or predicate handler
- Takes for true: A model that defines none, where or create! on its class keeps its own
- Lean model: [QueryConditions.lean](gems/activerecord/query_conditions/QueryConditions.lean)

### record_callbacks

A record runs its own after_create and after_destroy blocks.

- Folder: [gems/activerecord/record_callbacks](gems/activerecord/record_callbacks/)
- Reads the signatures after: `model_members`
- Stands on activerecord: 0 lines of 1 file
- Stands on activemodel: 0 lines of 1 file
- Stands on activesupport: 0 lines of 1 file
- Reads from the locked code on each run: the receiver of each block from the identity of a fresh record on save and destroy
- Conformance: runs on the gems that the conformances share
- Takes for true: the model keeps the Active Record registration methods and the Active Support callback runner
- Lean model: [RecordCallbacks.lean](gems/activerecord/record_callbacks/RecordCallbacks.lean)

### relation_class_methods

A model's public class methods called on its relation, run scoped to that relation: untyped members on the relation unless the relation answers the name first.

- Folder: [gems/activerecord/relation_class_methods](gems/activerecord/relation_class_methods/)
- Reads the signatures after: `model_members`
- Stands on activerecord: 6 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record relation scoping and class method forwarding
- Takes for true: Public class methods declared in the model's own class body
- Lean model: [RelationClassMethods.lean](gems/activerecord/relation_class_methods/RelationClassMethods.lean)

### relation_iteration

each on a model's relation, association relation, and collection: with a block it yields the model's records and returns them as an array, and without one it gives an enumerator of them.

- Folder: [gems/activerecord/relation_iteration](gems/activerecord/relation_iteration/)
- Reads the signatures after: `model_members`
- Stands on activerecord: 11 lines of 5 files
- Stands on activesupport: 2 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record relation delegation and record loading
- Lean model: [RelationIteration.lean](gems/activerecord/relation_iteration/RelationIteration.lean)

### selected_columns

select and reselect with the model's own columns on the class, a relation, or a collection give a relation of the model; select with a block gives an Array of its records.

- Folder: [gems/activerecord/selected_columns](gems/activerecord/selected_columns/)
- Reads the signatures after: `model_members`
- Stands on activerecord: 5 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: The model's class body does not define select or reselect, and no module it extends does
- Takes for true: A record of a relation that selected some columns raises ActiveModel::MissingAttributeError on a reader of another column: the type does not refuse that call
- Lean model: [SelectedColumns.lean](gems/activerecord/selected_columns/SelectedColumns.lean)

### validations

A model's validates of a nullable string column with presence, uniqueness, a literal maximum length, or a literal format: one overload of validates for that column and those options.

- Folder: [gems/activemodel/validations](gems/activemodel/validations/)
- Reads the signatures after: `model_members`
- Stands on activemodel: 5 lines of 4 files
- Stands on activerecord: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: Built-in validators without conditions or custom messages
- Takes for true: A validated string column keeps its schema type
- Lean model: [Validations.lean](gems/activemodel/validations/Validations.lean)

### virtual_attributes

A model's attribute of the integer, string, or boolean type that names no column: the record reads it as the type casts it, which may be nil, and writes it with a value of that type or nil.

- Folder: [gems/activerecord/virtual_attributes](gems/activerecord/virtual_attributes/)
- Reads the signatures after: `model_members`
- Stands on activemodel: 9 lines of 6 files
- Stands on activerecord: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: The class body declares the attribute once, and no other macro of the class body names it: a macro such as serialize or normalizes puts its own type around the attribute's
- Takes for true: A value written to an integer or string attribute has Ruby's own to_i and to_s: an object whose own to_i gives another class makes the reader give that class, and only code the checker does not type can write one
- Lean model: [VirtualAttributes.lean](gems/activerecord/virtual_attributes/VirtualAttributes.lean)

### column_plucks

pluck of one column gives an Array of the column's type, of two columns an Array of pairs in the order asked for, and of three or more an Array of untyped rows, on the class, a relation, a collection, and a left-joined relation.

- Folder: [gems/activerecord/column_plucks](gems/activerecord/column_plucks/)
- Reads the signatures after: `joined_relations`
- Stands on activerecord: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record pluck, with no custom pluck on the relation
- Takes for true: A model that defines pluck on its class keeps its own
- Lean model: [ColumnPlucks.lean](gems/activerecord/column_plucks/ColumnPlucks.lean)

### column_predicates

Each column's query predicate (`name?`) and four dirty predicates (`name_changed?`, `name_previously_changed?`, `saved_change_to_name?`, `will_save_change_to_name?`) return bool unless already declared.

- Folder: [gems/activerecord/column_predicates](gems/activerecord/column_predicates/)
- Reads the signatures after: `enum_members`
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record query and dirty attribute predicates
- Takes for true: No custom predicate override unless defined directly in the model's class body
- Lean model: [ColumnPredicates.lean](gems/activerecord/column_predicates/ColumnPredicates.lean)

### column_writers

Each column whose writer is Active Record's takes the type of its create_attributes field and returns the value it was handed, where Model.new is typed or a booted copy lists custom writers above Active Record.

- Folder: [gems/activerecord/column_writers](gems/activerecord/column_writers/)
- Reads the signatures after: `construction`
- Stands on activemodel: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record generated column writers and Active Model attribute assignment
- Takes for true: No custom writer added dynamically after boot unless listed by the booted copy
- Lean model: [ColumnWriters.lean](gems/activerecord/column_writers/ColumnWriters.lean)

### relation_batches

find_each and find_in_batches on a model, its relation, and its collection: with a block they yield the model's records, one by one or as arrays, and return nil, and without one they give an enumerator of what the block would take; in_batches, for the gem, yields relations of the model (on a collection, untyped) and returns nil, or without a block a BatchEnumerator.

- Folder: [gems/activerecord/relation_batches](gems/activerecord/relation_batches/)
- Reads the signatures after: `relation_iteration`
- Stands on activerecord: 9 lines of 3 files
- Stands on activesupport: 2 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: a model's relation class, its collection class, and its own object answer find_each, find_in_batches, and in_batches with Active Record's own defs; the gem withholds the type where the app holds another
- Lean model: [RelationBatches.lean](gems/activerecord/relation_batches/RelationBatches.lean)

### attribute_index

A record's [] reads each known column, enum, or alias with its attribute type (and any other Symbol or String untyped), and keeps Active Record's writer for a stored column with a custom reader.

- Folder: [gems/activerecord/attribute_index](gems/activerecord/attribute_index/)
- Reads the signatures after: `column_writers`
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary Active Record attribute [] lookup and generated attribute writers
- Takes for true: No custom [] override unless defined directly in the model's class body
- Lean model: [AttributeIndex.lean](gems/activerecord/attribute_index/AttributeIndex.lean)

### record_finders

first, last, and take on a model, its relation, its association relation, and its collection: one record of the model or nil, and with a count an Array of the model's records. Their forms ending in ! return one record or raise.

- Folder: [gems/activerecord/record_finders](gems/activerecord/record_finders/)
- Reads the signatures after: `relation_batches`
- Stands on activerecord: 26 lines of 6 files
- Stands on activesupport: 2 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: a model's relation class, its collection class, and its own object answer first, last, take and their forms ending in ! with Active Record's own defs; the gem withholds the type where the app holds another
- Lean model: [RecordFinders.lean](gems/activerecord/record_finders/RecordFinders.lean)

### record_persistence

save, update, update!, assign_attributes, update_columns, update_column, increment, decrement, toggle, their ! forms, and destroy! on a record: the arguments the registry builds from the model, and the result the body gives.

- Folder: [gems/activerecord/record_persistence](gems/activerecord/record_persistence/)
- Reads the signatures after: `record_finders`
- Stands on activerecord: 33 lines of 6 files
- Stands on activemodel: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: a record answers these methods with Active Record's own defs: the gem withholds the type where the app holds another, and the type of update, update!, and toggle! falls with save and save!
- Lean model: [RecordPersistence.lean](gems/activerecord/record_persistence/RecordPersistence.lean)

### row_counts

update_all and delete_all on a model's relation and its own object, and update_all on its collection, give the count of rows the statement changed, an Integer, where every database configuration names SQLite3's adapter.

- Folder: [gems/activerecord/row_counts](gems/activerecord/row_counts/)
- Reads the signatures after: `record_finders`
- Stands on activerecord: 26 lines of 10 files
- Stands on activesupport: 3 lines of 3 files
- Conformance: runs on the gems that the conformances share
- Takes for true: SQLite3::Database#changes gives an Integer, as the sqlite3 gem's C code makes it
- Takes for true: a model's relation class, its collection class, and its own object answer update_all and delete_all with Active Record's own defs; the gem withholds the type where the app holds another
- Lean model: [RowCounts.lean](gems/activerecord/row_counts/RowCounts.lean)

## After the stage `model_sheets`

### extended_collections

A relation of a has_many collection that a module extends keeps the module after where, where.not, order, limit, and includes, and the collection's other methods are the target's.

- Folder: [gems/activerecord/extended_collections](gems/activerecord/extended_collections/)
- Reads the signatures after: `model_sheets`
- Conformance: none
- Takes for true: The relation steps keep the modules that extend the collection, as the conformance of the association extension contract saw on the collection, after where, after where.not, and after the steps that follow
- Takes for true: The model query stage gives the target's rows, query, and where-chain interfaces
- Lean model: [ExtendedCollections.lean](gems/activerecord/extended_collections/ExtendedCollections.lean)
- Its certificate also uses the model of: `association_extensions`
- Its certificate also uses the model of: `money`

### through_collections

A relation of a has_many through is a query of the collection after where, where.not, order, limit, and includes; it has no create! and no destroy_all, and delete_all gives the count it deleted.

- Folder: [gems/activerecord/through_collections](gems/activerecord/through_collections/)
- Reads the signatures after: `extended_collections`
- Conformance: none
- Takes for true: create! on the collection raises and writes nothing, and delete_all on a query deletes the rows it selects, as the conformance of the through association contract saw
- Takes for true: The model query stage gives the target's rows, query, and where-chain interfaces
- Lean model: [ThroughCollections.lean](gems/activerecord/through_collections/ThroughCollections.lean)

### data_members

A method in a Data.define block reads the members of the new class.

- Folder: [shapes/data_members](shapes/data_members/), a rule about the shape of any application's code
- Reads the signatures after: `through_collections`
- Conformance: runs on the gems that the conformances share
- Takes for true: Ruby's Data and its define method are unchanged and no code reopens the new class
- Lean model: [DataMembers.lean](shapes/data_members/DataMembers.lean)

### named_scopes

Named scopes of a model: each gives the model's query on the class and on the query, and a nil filter with an extension block of ordering methods gives a narrowed query.

- Folder: [gems/activerecord/named_scopes](gems/activerecord/named_scopes/)
- Reads the signatures after: `through_collections`
- Its part `included` stands on activesupport: 1 line of 1 file
- Conformance: none
- Takes for true: The scope facts (scope, reserved_relation_methods) are the model query stage's: its marker lines and its conformance stand for them
- Takes for true: A scope's lambda runs on the model's relation and a nil body gives that relation back
- Takes for true: The methods of an extension block are added to the relation the scope gives
- Lean model: [NamedScopes.lean](gems/activerecord/named_scopes/NamedScopes.lean)

### primary_abstract_class

ActiveRecord::Base.primary_abstract_class takes no argument and gives its receiver.

- Folder: [gems/activerecord/primary_abstract_class](gems/activerecord/primary_abstract_class/)
- Reads the signatures after: `through_collections`
- Stands on activerecord: 4 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: ordinary schema decoding, association scopes and model construction
- Takes for true: no custom method dispatch or later overrides
- Lean model: [PrimaryAbstractClass.lean](gems/activerecord/primary_abstract_class/PrimaryAbstractClass.lean)

### concerns

A model concern whose included block installs one ordered scope, with a class method that gives model_name.human and an instance method that interpolates it with a reader: its module and interfaces, each host's scope, and a single-table subclass's narrowed query.

- Folder: [gems/activesupport/concerns](gems/activesupport/concerns/)
- Reads the signatures after: `named_scopes`
- Stands on activemodel: 3 lines of 1 file
- Stands on activesupport: 3 lines of 1 file
- Stands on i18n: 2 lines of 1 file
- Its part `single_table` stands on activerecord: 7 lines of 3 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Literal model hosts in the scanned source
- Takes for true: Standard Concern, schema and model name dispatch
- Takes for true: No later overrides or dynamically loaded hosts
- Takes for true: Narrowing requires ordinary single-table inheritance
- Lean model: [Concerns.lean](gems/activesupport/concerns/Concerns.lean)

### missing_delegation

A model that says delegate_missing_to with an association reader answers each public column reader of the target that it does not define itself, with the target's type, made optional by allow_nil: true.

- Folder: [gems/activesupport/missing_delegation](gems/activesupport/missing_delegation/)
- Reads the signatures after: `concerns`
- Stands on activesupport: 7 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: Ordinary public association readers and delegation
- Takes for true: No later method overrides or extra loading
- Lean model: [MissingDelegation.lean](gems/activesupport/missing_delegation/MissingDelegation.lean)

## After the stage `model_queries`

### application_surface

Rails.application, its string configuration options, its route set and URL helpers, the classes that include those helpers, and the class methods that forward to one of them.

- Folder: [gems/railties/application_surface](gems/railties/application_surface/)
- Reads the signatures after: `model_queries`
- Stands on railties: 9 lines of 4 files
- Stands on actionpack: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: Configuration and application boot run before app code
- Takes for true: Rails keeps the configured application and routes
- Takes for true: Literal configuration assignments are not replaced later
- Lean model: [ApplicationSurface.lean](gems/railties/application_surface/ApplicationSurface.lean)

### cop_base

A custom cop inherits add_offense from the locked RuboCop base.

- Folder: [gems/rubocop/cop_base](gems/rubocop/cop_base/)
- Reads the signatures after: `model_queries`
- Stands on rubocop: 0 lines of 1 file
- Reads from the locked code on each run: the public method owner and parameters from a fresh subclass of the locked base
- Conformance: runs on the target's own bundle
- Takes for true: the application leaves the RuboCop namespace and base methods in place
- Lean model: [CopBase.lean](gems/rubocop/cop_base/CopBase.lean)

### duration

Integer durations: 1.minute to 2.days give a Duration, and ago, since, and from_now give a Time or a TimeWithZone.

- Folder: [gems/activesupport/duration](gems/activesupport/duration/)
- Reads the signatures after: `application_surface`
- Stands on activesupport: 30 lines of 5 files
- Reads from the locked code on each run: the singular names of weeks, months, and years, read from the aliases of the locked class bodies
- Conformance: runs on the gems that the conformances share
- Takes for true: Float and Integer compare with a value that is no Numeric through that value's coerce, and raise when the comparison gives nil
- Lean model: [Duration.lean](gems/activesupport/duration/Duration.lean)

### core_ext

Core extensions of Active Support: blank? and present? give bool, html_safe a SafeBuffer, to_sentence a String, and beginning_of_day, change, pluralize, delegate, and the comparisons of a TimeWithZone keep to their classes, as do its httpdate, strftime, month, day, monday?, between?, the difference of two times, and a Time compared with it; remove, parameterize, starts_with?, ends_with?, megabytes, and compact_blank keep to their classes, and try is untyped.

- Folder: [gems/activesupport/core_ext](gems/activesupport/core_ext/)
- Reads the signatures after: `duration`
- Stands on activesupport: 66 lines of 15 files
- Reads from the locked code on each run: the readers that ActiveSupport::TimeWithZone hands to its time, read from the locked loop that defines them
- Reads from the locked code on each run: the methods that Time#- and Time#<=> run, read from the order of the locked aliases
- Reads from the locked code on each run: that String#starts_with? and #ends_with? are aliases of start_with? and end_with?, read from the locked class body
- Reads from the locked code on each run: that Object includes ActiveSupport::Tryable, read from the locked class body
- Conformance: runs on the gems that the conformances share
- Lean model: [CoreExt.lean](gems/activesupport/core_ext/CoreExt.lean)

### blank_literals

blank? and present? of nil, false, and true give the literal that each body is: nil and false are blank, true is present.

- Folder: [gems/activesupport/blank_literals](gems/activesupport/blank_literals/)
- Reads the signatures after: `core_ext`
- Stands on activesupport: 6 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: no file of the application defines blank? or present? again on NilClass, FalseClass, or TrueClass
- Lean model: [BlankLiterals.lean](gems/activesupport/blank_literals/BlankLiterals.lean)

### record_presence

The two Active Record core predicates return opposite literals for every record.

- Folder: [gems/activerecord/record_presence](gems/activerecord/record_presence/)
- Reads the signatures after: `core_ext`
- Stands on activerecord: 2 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: dispatch reaches the reviewed ActiveRecord::Core body with no intervening override
- Lean model: [RecordPresence.lean](gems/activerecord/record_presence/RecordPresence.lean)

### transaction

Active Record transactions: transaction gives the block's value or nil, and the handle's closed? gives nil, true, or a state.

- Folder: [gems/activerecord/transaction](gems/activerecord/transaction/)
- Reads the signatures after: `core_ext`
- Stands on activerecord: 15 lines of 4 files
- Reads from the locked code on each run: the values ActiveRecord::Transaction#closed? returns, read from the locked TransactionState
- Conformance: runs on the gems that the conformances share
- Lean model: [Transaction.lean](gems/activerecord/transaction/Transaction.lean)

### global_id

GlobalID for records: GlobalID.parse, the readers of a global id, and to_global_id, to_gid, and to_gid_param on a model.

- Folder: [gems/globalid/global_id](gems/globalid/global_id/)
- Reads the signatures after: `transaction`
- Stands on globalid: 12 lines of 4 files
- Stands on base64: 2 lines of 1 file
- Stands on uri: 1 line of 1 file
- Conformance: runs on gems installed from the locked archives
- Takes for true: the application loads GlobalID's railtie, as Rails does
- Takes for true: no file of the application defines these methods again
- Lean model: [GlobalId.lean](gems/globalid/global_id/GlobalId.lean)

### reader_expressions

A model method that is one expression over typed readers: present?, split with a literal separator, or a difference with a floor behind a nil guard.

- Folder: [gems/activesupport/reader_expressions](gems/activesupport/reader_expressions/)
- Reads the signatures after: `global_id`
- Stands on activesupport: 3 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: no file of the application redefines present?, blank?, or empty? on the classes a reader returns
- Lean model: [ReaderExpressions.lean](gems/activesupport/reader_expressions/ReaderExpressions.lean)

### collection_counts

A plain collection counts a column expression and gives an Integer.

- Folder: [gems/activerecord/collection_counts](gems/activerecord/collection_counts/)
- Reads the signatures after: `reader_expressions`
- Stands on activerecord: 5 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: the collection uses Active Record's synchronous count and the application does not replace its association scope
- Lean model: [CollectionCounts.lean](gems/activerecord/collection_counts/CollectionCounts.lean)

### job_concurrency

Solid Queue gives jobs a concurrency limit with a required key and four optional settings.

- Folder: [gems/solid_queue/job_concurrency](gems/solid_queue/job_concurrency/)
- Reads the signatures after: `reader_expressions`
- Stands on solid_queue: 5 lines of 2 files
- Reads from the locked code on each run: the initializer includes ActiveJob::ConcurrencyControls on the active_job load hook
- Conformance: runs on the application of the run, booted in its test environment
- Takes for true: the application does not replace the concurrency settings after boot
- Lean model: [JobConcurrency.lean](gems/solid_queue/job_concurrency/JobConcurrency.lean)

### perform_all_later

ActiveJob.perform_all_later gives nil.

- Folder: [gems/activejob/perform_all_later](gems/activejob/perform_all_later/)
- Reads the signatures after: `reader_expressions`
- Stands on activejob: 5 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: no file of the application redefines ActiveJob.perform_all_later
- Lean model: [PerformAllLater.lean](gems/activejob/perform_all_later/PerformAllLater.lean)

## After the stage `model_surface`

### attachments

The reader has_one_attached makes is an ActiveStorage::Attached::One, the reader has_many_attached makes is an ActiveStorage::Attached::Many, neither is nil, and attached? on each is a bool.

- Folder: [gems/activestorage/attachments](gems/activestorage/attachments/)
- Reads the signatures after: `model_surface`
- Stands on activestorage: 8 lines of 3 files
- Conformance: runs on gems installed from the locked archives
- Takes for true: no file of the application defines the reader again on a model that calls the macro
- Takes for true: ActiveStorage::Attached::Model is included in the model's ancestors, as Active Record loads it
- Lean model: [Attachments.lean](gems/activestorage/attachments/Attachments.lean)

### capybara

Capybara's DSL on integration tests: page, the clicks, fill_in, select, check, the matchers, all, and text, where the test helper includes Capybara::DSL.

- Folder: [gems/capybara/capybara](gems/capybara/capybara/)
- Reads the signatures after: `model_surface`
- Stands on capybara: 42 lines of 8 files
- Reads from the locked code on each run: the DSL's forwarding of each of the session's DSL_METHODS to page, read from the class body of Capybara::DSL
- Reads from the locked code on each run: the session's DSL_METHODS as its node, session, and modal methods, and its forwarding of each node method to the current scope, read from the class body of Capybara::Session
- Reads from the locked code on each run: the aliases within_element, click_on, find_all, and has_content?, read from the class bodies that write them
- Conformance: runs on the target's own bundle
- Takes for true: the test helper includes Capybara::DSL in ActionDispatch::IntegrationTest
- Takes for true: rack_test returns for the pinned Capybara
- Takes for true: visit returns the driver's result and stays untyped
- Takes for true: within returns its block and stays untyped
- Lean model: [Capybara.lean](gems/capybara/capybara/Capybara.lean)

### devise

Devise's helpers for each literal devise_for in the routes, and the test helpers sign_in and login_as where a test class includes their module.

- Folder: [gems/devise/devise](gems/devise/devise/)
- Reads the signatures after: `capybara`
- Stands on devise: 20 lines of 4 files
- Stands on warden: 13 lines of 2 files
- Stands on actionpack: 9 lines of 6 files
- Conformance: runs on the target's own bundle
- Asks the application: `config/routes.rb`
- Takes for true: devise_for is a literal symbol at the top of the draw block
- Takes for true: current_<scope> returns the mapping class or nil
- Takes for true: a test helper include is written in the class body
- Lean model: [Devise.lean](gems/devise/devise/Devise.lean)

## After the stage `with_application`

### any_instance

A class with the mocking methods returns the same instance proxy on each successful call.

- Folder: [gems/mocha/any_instance](gems/mocha/any_instance/)
- Reads the signatures after: `with_application`
- Stands on mocha: 1 line of 1 file
- Conformance: runs on gems installed from the locked archives
- Takes for true: the library still builds its own instance proxy and no other gem overwrites the variable
- Lean model: [AnyInstance.lean](gems/mocha/any_instance/AnyInstance.lean)

### column_writes

A column writer of Active Record changes what the column's reader gives and what the reader of a belongs_to whose key is the column gives, and no other reader of the record.

- Folder: [gems/activerecord/column_writes](gems/activerecord/column_writes/)
- Reads the signatures after: `with_application`
- Stands on activerecord: 7 lines of 6 files
- Stands on activemodel: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: no file of the app defines the column writer, _write_attribute, or the belongs_to reader again, and no module the app or a gem puts in front of Active Record's does
- Takes for true: the reader of a has_one, which can read through a belongs_to of the record, is taken as changed by every column writer
- Lean model: [ColumnWrites.lean](gems/activerecord/column_writes/ColumnWrites.lean)

### configure_block

The application runs its configure block on itself and passes itself as the argument.

- Folder: [gems/railties/configure_block](gems/railties/configure_block/)
- Reads the signatures after: `with_application`
- Stands on railties: 1 line of 1 file
- Conformance: runs on gems installed from the locked archives
- Takes for true: The application keeps the same configure and instance_eval methods from configuration through boot.
- Lean model: [ConfigureBlock.lean](gems/railties/configure_block/ConfigureBlock.lean)

### custom_matchers

The matcher methods that a spec defines on RSpec::Matchers by name.

- Folder: [gems/rspec-expectations/custom_matchers](gems/rspec-expectations/custom_matchers/)
- Reads the signatures after: `with_application`
- Stands on rspec-expectations: 9 lines of 2 files
- Stands on rspec-support: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: the spec loads its matcher declarations before using them and does not replace RSpec::Matchers or the DSL
- Lean model: [CustomMatchers.lean](gems/rspec-expectations/custom_matchers/CustomMatchers.lean)

### helper_tests

The helper a test of Action View tests: a direct subclass of ActionView::TestCase includes the module that `tests` names, else the first module that its own name leads to with Test taken off, when it makes an instance.

- Folder: [gems/actionview/helper_tests](gems/actionview/helper_tests/)
- Reads the signatures after: `with_application`
- Stands on actionview: 6 lines of 1 file
- Stands on actionpack: 2 lines of 1 file
- Stands on activesupport: 3 lines of 1 file
- Conformance: runs on gems installed from the locked archives
- Takes for true: the test does not set helper_class itself, and calls `tests` with a constant written in its body or not at all
- Takes for true: no file of the application defines the methods below again
- Lean model: [HelperTests.lean](gems/actionview/helper_tests/HelperTests.lean)

### memoized_helpers

RSpec's memoized helpers: let, let!, subject, and subject! define a method of the example group that stores what the block written with the call gives on the method's first call in an example, and returns it then and after.

- Folder: [gems/rspec-core/memoized_helpers](gems/rspec-core/memoized_helpers/)
- Reads the signatures after: `with_application`
- Stands on rspec-core: 7 lines of 1 file
- Conformance: runs on gems installed from the locked archives
- Takes for true: no example calls a memoized helper in a before(:context) or after(:context) hook, where rspec-core raises instead
- Takes for true: no file of the application defines a method of the same name on the group again, other than with a memoized helper or a def the text shows
- Lean model: [MemoizedHelpers.lean](gems/rspec-core/memoized_helpers/MemoizedHelpers.lean)

### migrations

A migration and a schema file: the names a migration answers through its connection, the block of create_table and change_table, and the self of ActiveRecord::Schema[version].define, where every database configuration names one adapter.

- Folder: [gems/activerecord/migrations](gems/activerecord/migrations/)
- Reads the signatures after: `with_application`
- Stands on activerecord: 28 lines of 9 files
- Stands on activesupport: 1 line of 1 file
- Its part `versions` stands on activerecord: 17 lines of 2 files
- Its part `behavior` stands on activerecord: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: no code of the app defines method_missing, execute_operation, compatible_table_definition, create_table, or change_table on a migration ahead of Active Record's, nor method_missing on its compatibility behavior, and no code of the app replaces the adapter's create_table_definition or update_table_definition
- Lean model: [Migrations.lean](gems/activerecord/migrations/Migrations.lean)

### partial_renders

A partial Action View renders by a name written as a literal: `render "name"` and `render partial: "name"`, with or without object: and collection:, in a template, a controller, or a mailer, runs with the view that renders it, or with the view context of the controller or the mailer that does. A template that renders an instance variable renders the name its controller wrote to it, in that controller's view.

- Folder: [gems/actionview/partial_renders](gems/actionview/partial_renders/)
- Reads the signatures after: `with_application`
- Stands on actionview: 29 lines of 9 files
- Stands on actionpack: 7 lines of 5 files
- Conformance: runs on gems installed from the locked archives
- Takes for true: the name of the partial is a literal the code writes, so Reflect reads the partial it renders
- Takes for true: a variable a template renders holds a name its controller wrote as a literal, and nothing else writes it, as by instance_variable_set
- Takes for true: a render given a layout: or a block renders the partial in the same view, which the conformance does not see
- Takes for true: no file of the application defines render, render_to_body, or view_context again
- Lean model: [PartialRenders.lean](gems/actionview/partial_renders/PartialRenders.lean)

### predicate_matchers

RSpec's dynamic predicate matchers: each be_<x>, be_a_<x>, be_an_<x>, and have_<x> that RSpec::Matchers answers in method_missing, where no def holds the name and some class or module holds the predicate it calls.

- Folder: [gems/rspec-expectations/predicate_matchers](gems/rspec-expectations/predicate_matchers/)
- Reads the signatures after: `with_application`
- Stands on rspec-expectations: 4 lines of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: no code of the app defines method_missing on RSpec::Matchers or on a module a group includes; a name is declared only where no class or module the gem reads holds a def of it, and some class or module holds its predicate
- Lean model: [PredicateMatchers.lean](gems/rspec-expectations/predicate_matchers/PredicateMatchers.lean)

### routed_tests

The route helpers of a test of Action Dispatch: an integration test, and any class that includes its integration runner, answers them through its integration session, and a system test through its url_helpers object, each of which includes the route helpers of the test app.

- Folder: [gems/actionpack/routed_tests](gems/actionpack/routed_tests/)
- Reads the signatures after: `with_application`
- Stands on actionpack: 5 lines of 2 files
- Conformance: runs on gems installed from the locked archives
- Takes for true: the test app is the Rails application, as the Action Dispatch railtie sets it
- Takes for true: no file of the application defines the methods below again, or method_missing in a test
- Takes for true: a class that includes the runner defines no method_missing that comes before the runner's
- Lean model: [RoutedTests.lean](gems/actionpack/routed_tests/RoutedTests.lean)

### rule_blocks

The block of a Parslet rule runs with self the parser whose method the rule defines, which is also the block's one argument.

- Folder: [gems/parslet/rule_blocks](gems/parslet/rule_blocks/)
- Reads the signatures after: `with_application`
- Stands on parslet: 4 lines of 2 files
- Conformance: runs on gems installed from the locked archives
- Takes for true: no file of the application defines rule again on a parser class, or calls the block that rule keeps in another way
- Lean model: [RuleBlocks.lean](gems/parslet/rule_blocks/RuleBlocks.lean)

### saved_belongs_to_readers

The reader of a belongs_to whose key column is NOT NULL and has a foreign key to the target's table gives the target on a saved record: it is nil only until the record is saved.

- Folder: [gems/activerecord/saved_belongs_to_readers](gems/activerecord/saved_belongs_to_readers/)
- Reads the signatures after: `with_application`
- Stands on activerecord: 8 lines of 3 files
- Conformance: runs on the gems that the conformances share
- Takes for true: No row of the target is deleted between the load of the record and the read
- Takes for true: The code does not assign nil to the reader or to the key of a saved record
- Takes for true: The reader runs on a record that the database holds: a callback before the first save, and code on a record from `new`, can see the nil
- Takes for true: The foreign key is checked by the database for every row: it was added with validation and is not deferred
- Lean model: [SavedBelongsToReaders.lean](gems/activerecord/saved_belongs_to_readers/SavedBelongsToReaders.lean)

### saved_column_readers

The reader of a NOT NULL integer, string, text, boolean, or datetime column gives a value on a saved record: it is nil only until the record is saved.

- Folder: [gems/activerecord/saved_column_readers](gems/activerecord/saved_column_readers/)
- Reads the signatures after: `with_application`
- Stands on activemodel: 9 lines of 5 files
- Its part `datetime` stands on activemodel: 1 line of 1 file
- Its part `datetime` stands on activerecord: 1 line of 1 file
- Conformance: runs on the gems that the conformances share
- Takes for true: Each stored value is one that the column's own type wrote: a row that other SQL wrote can hold a value that the type reads as nil, such as an empty string in a boolean column or a zero date
- Takes for true: The code does not assign nil to the attribute of a saved record
- Takes for true: The reader runs on a record that the database holds: a callback before the first save, and code on a record from `new`, can see the nil
- Lean model: [SavedColumnReaders.lean](gems/activerecord/saved_column_readers/SavedColumnReaders.lean)

### spec_groups

Rails includes its matchers in every group and the registered module for its type in each typed group, with the concerns that module depends on ahead of it. When the helper enables file location inference, a matching folder supplies a missing type.

- Folder: [gems/rspec-rails/spec_groups](gems/rspec-rails/spec_groups/)
- Reads the signatures after: `with_application`
- Stands on rspec-rails: 7 lines of 3 files
- Stands on activesupport: 1 line of 1 file
- Stands on rspec-core: 1 line of 1 file
- Stands on actionview: 6 lines of 1 file
- Stands on actionpack: 2 lines of 1 file
- Conformance: runs on gems installed from the locked archives
- Takes for true: the group does not replace its described class or helper class and runs the controller setup before it calls a route
- Takes for true: the adapter still calls define_assertion_delegators on inclusion and the delegator includes the same assertion module
- Takes for true: the application does not replace RSpec's configuration or change the module filters after the helper loads
- Lean model: [SpecGroups.lean](gems/rspec-rails/spec_groups/SpecGroups.lean)

### store_fields

A typed store yields its builder. Its string, boolean and integer declarations return field definitions.

- Folder: [gems/activerecord-typedstore/store_fields](gems/activerecord-typedstore/store_fields/)
- Reads the signatures after: `with_application`
- Stands on activerecord-typedstore: 3 lines of 3 files
- Conformance: runs on gems installed from the locked archives
- Takes for true: the standard constructors of the store builder and field
- Lean model: [StoreFields.lean](gems/activerecord-typedstore/store_fields/StoreFields.lean)

### stream_partials

A partial a Turbo stream action renders: an action called on turbo_stream with a target, no content, no block, and partial:, renders the partial with the view that called turbo_stream.

- Folder: [gems/turbo-rails/stream_partials](gems/turbo-rails/stream_partials/)
- Reads the signatures after: `with_application`
- Stands on turbo-rails: 17 lines of 2 files
- Conformance: runs on gems installed from the locked archives
- Takes for true: the target of the action answers no render_in, so the action renders the partial and not the target
- Takes for true: no file of the application defines turbo_stream or the actions again
- Lean model: [StreamPartials.lean](gems/turbo-rails/stream_partials/StreamPartials.lean)

### unsaved_callbacks

The validate, validation, save, create, and update callbacks before the write, and the initialize callbacks, run on a record whose row is not written yet or holds other values: the code they reach can see a nil that a saved record does not give.

- Folder: [gems/activerecord/unsaved_callbacks](gems/activerecord/unsaved_callbacks/)
- Reads the signatures after: `with_application`
- Stands on activerecord: 11 lines of 4 files
- Stands on activemodel: 3 lines of 2 files
- Conformance: runs on the gems that the conformances share
- Takes for true: A call on self reaches the method that the booted copy says the model defines: code that sends a computed name, or a method that a module adds after the boot, is not followed
- Takes for true: A callback whose filter is another object, such as a validator, runs its own code with the record as an argument; the walk does not follow it
- Lean model: [UnsavedCallbacks.lean](gems/activerecord/unsaved_callbacks/UnsavedCallbacks.lean)

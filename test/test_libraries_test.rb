# frozen_string_literal: true

require_relative "test_helper"

# The libraries a test helper requires. The shop's bundle holds
# rspec-expectations and rspec-mocks in its test group, which its boot in
# development does not load. Reflect requires the files a helper names once
# every other fact is read, and the spec groups include the modules
# rspec-core mixes into every group.
class TestLibrariesTest < Minitest::Test
  def test_custom_matchers_keep_helpers_on_their_own_instances
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.open(File.join(dir, "config/sigfactory.rb"), "a") { _1.puts "\nSigfactory.check_tests = true" }
      FileUtils.mkdir_p(File.join(dir, "spec"))
      File.write(File.join(dir, "spec/spec_helper.rb"), "require \"rspec/expectations\"\n")
      File.write(File.join(dir, "spec/order_spec.rb"), <<~SPEC)
        RSpec::Matchers.define :cost_coins do |amount|
          def price(n)
            return price(n - 1) if n > 1
            Order.new
          end
          match do |order|
            price(amount) == order
          end
          failure_message do
            price(amount).to_s
          end
        end
        RSpec::Matchers.define :be_paid do
          def paid
            price(2)
          end
          match { paid }
        end
        Object.new.price(2)
      SPEC
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, [out, err].join
      files = Dir.glob(File.join(dir, "sig/sigfactory/sigfactory/matcher*.rbs"))
      assert_equal 2, files.size, files.inspect
      _, out, err = Shop.sigfactory(dir, "check")
      messages = (out + err).lines.grep(/order_spec.rb:/)
      assert_equal [15,19], messages.map { _1[/order_spec.rb:(\d+)/, 1].to_i }.sort, messages.join
    end
  end

  def test_custom_matchers_need_a_literal_and_the_loaded_dsl
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.open(File.join(dir, "config/sigfactory.rb"), "a") { _1.puts "\nSigfactory.check_tests = true" }
      FileUtils.mkdir_p(File.join(dir, "spec"))
      File.write(File.join(dir, "spec/spec_helper.rb"), "require \"rspec/expectations\"\n")
      File.write(File.join(dir, "spec/order_spec.rb"), <<~SPEC)
        RSpec::Matchers.define :cost_coins do |amount|
          match { |order| order.total == amount }
        end
        RSpec::Matchers.define_negated_matcher :avoid_price, :cost_coins
        RSpec::Matchers.define name do
          raise
        end
        RSpec.describe Order do
          it "checks the price" do
            expect(Order.new).to cost_coins(3)
            expect(Order.new).to avoid_price(4)
          end
        end
      SPEC
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, [out, err].join
      text = File.read(File.join(dir, "sig/sigfactory/r_spec/matchers.rbs"))
      %w[cost_coins avoid_price].each { |name| assert_includes text, "def #{name}: (*untyped, **untyped)" }
      _, out, = Shop.sigfactory(dir, "untyped", "--all")
      assert_includes out, "the name is not a literal"
    end
  end

  def test_a_module_alone_does_not_enable_a_group
    require "sigfactory/reflect"
    refute Sigfactory::Reflect.registered_group?(nil, "Enumerable", "mailbox")
    refute Sigfactory::Reflect.registered_group?([[Enumerable, { type: :request }]], "Enumerable", "mailbox")
    refute Sigfactory::Reflect.registered_group?([[Enumerable, { type: :mailbox, slow: true }]], "Enumerable", "mailbox")
    assert Sigfactory::Reflect.registered_group?([[Enumerable, { type: :mailbox }]], "Enumerable", "mailbox")
  end

  def test_a_group_uses_the_helper_rule_only_for_a_missing_type_and_reviewed_bodies
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      helper = "spec/rails_helper.rb"
      path = "spec/requests/order_spec.rb"
      FileUtils.mkdir_p(File.join(dir, "spec/requests"))
      File.write(File.join(dir, helper), "require \"rspec/rails\"\n")
      File.write(File.join(dir, path), <<~SPEC)
        RSpec.describe Order do
          context "when paid" do
          end
        end
        RSpec.describe Order, type: :helper do
        end
        RSpec.describe Order, type: kind do
        end
      SPEC
      status, out, err = Shop.sigfactory(dir, "facts")
      assert_equal 0, status, [out, err].join("\n")
      facts = Sigfactory::Facts.load(File.join(dir, Sigfactory::Workspace::FACTS))
      reasons = {}
      names = lambda do |given|
        reasons.clear
        found = Sigfactory::Workspace.new(dir).outlines(given, [helper, path], group_reasons: reasons)
        found.filter_map do |row|
          next unless row.name.start_with?("Sigfactory::Specs::")

          row.includes.map(&:path).grep(/ExampleGroup$/)
        end
      end
      plain = Sigfactory::Workspace.new(dir).outlines(facts, [helper, path]).find { _1.name.start_with?("Sigfactory::Specs::") }
      assert_includes plain.includes.map(&:path), "RSpec::Rails::Matchers"
      # Each group module brings the concerns it depends on ahead of it.
      request = ["RSpec::Rails::RailsExampleGroup", "RSpec::Rails::RequestExampleGroup"]
      explicit = ["RSpec::Rails::RailsExampleGroup", "RSpec::Rails::HelperExampleGroup"]
      assert_equal [[], [], explicit, []], names.call(facts)
      assert_includes reasons.keys, "#{path}:1"
      File.open(File.join(dir, helper), "a") { _1.puts "RSpec.configure do |config|\n  config.infer_spec_type_from_file_location!\nend" }
      assert_equal [request, [], explicit, []], names.call(facts)
      assert_equal ["#{path}:7"], reasons.keys
      changed = facts.test_libraries.map { |lib| lib.with(group_bodies: lib.group_bodies.map { _1.with(digest: "0" * 64) }) }
      assert_equal [[], [], [], []], names.call(facts.with(test_libraries: changed))
      assert_match(/RSpec::Rails/, reasons.fetch("#{path}:1"))
      File.open(File.join(dir, helper), "a") { _1.puts "RSpec.configure { |c| c.define_derived_metadata { |m| m[:type] = :helper } }" }
      assert_equal [[], [], [], []], names.call(facts)
      assert_match(/derived metadata/, reasons.fetch("#{path}:5"))
    end
  end

  RAILS_HELPER = <<~RUBY
    require "rspec/rails"
    require_relative "support/mocks"
  RUBY

  SPEC = <<~RUBY
    RSpec.describe Order do
      it "reads the matchers and the mocks" do
        order = Order.new
        allow(order).to receive(:total).and_return(3)
        expect(order.total).to eq(3)
        expect(order).not_to be_nil
        no_such_helper
      end
    end
  RUBY

  # The rspec gems are required only where a test helper requires them,
  # and the step adds to its own section alone: without the helper, the
  # facts are the same but for it. Rails' own test helper is never
  # required, since it can change a database.
  def test_a_helpers_requires_change_no_other_fact
    Dir.mktmpdir do |with|
      Dir.mktmpdir do |without|
        [with, without].each { Shop.copy(_1, database: true) }
        FileUtils.mkdir_p(File.join(with, "spec/support"))
        File.write(File.join(with, "spec/rails_helper.rb"), RAILS_HELPER)
        File.write(File.join(with, "spec/support/mocks.rb"), "require \"rspec/mocks\"\nrequire \"no/such/file\"\n")
        found, none = [with, without].map do |dir|
          status, out, err = Shop.sigfactory(dir, "facts")
          assert_equal 0, status, [out, err].join("\n---\n")
          JSON.parse(File.read(File.join(dir, Sigfactory::Workspace::FACTS)))
        end
        rails = { "feature" => "rails/test_help", "helper" => "test/test_helper.rb", "gem" => "railties",
                  "skipped" => "it is a file of a Rails component, whose test parts come from contracts, not from a require", "error" => nil, "modules" => [], "outside" => [], "named" => [], "group_modules" => [], "group_bodies" => [], "group_dependencies" => {}, "patch_methods" => [], "patch_bodies" => [], "patches" => [] }
        assert_equal [rails], none["test_libraries"]
        rows = found["test_libraries"].map { _1.slice("feature", "helper", "gem", "skipped", "error", "modules") }
        assert_equal [rails.except("outside", "named", "group_modules", "group_bodies", "group_dependencies", "patch_methods", "patch_bodies", "patches"),
                      { "feature" => "rspec/rails", "helper" => "spec/rails_helper.rb", "gem" => "rspec-rails", "skipped" => nil, "error" => nil, "modules" => ["RSpec::Matchers"] },
                      { "feature" => "rspec/mocks", "helper" => "spec/support/mocks.rb", "gem" => "rspec-mocks", "skipped" => nil, "error" => nil, "modules" => ["RSpec::Mocks::ExampleMethods"] },
                      { "feature" => "no/such/file", "helper" => "spec/support/mocks.rb", "gem" => nil, "skipped" => "it is no lib file of a gem in the app's bundle", "error" => nil, "modules" => [] }], rows
        assert_equal none.except("test_libraries"), found.except("test_libraries")
      end
    end
  end

  def test_the_adapter_supplies_mocks_without_a_require_of_mocks
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      FileUtils.mkdir_p(File.join(dir, "spec"))
      File.write(File.join(dir, "spec/rails_helper.rb"), "require \"rspec/rails\"\n")
      %w[:rspec :mocha choice].each do |choice|
        File.write(File.join(dir, "spec/spec_helper.rb"), "RSpec.configure { |c| c.mock_with #{choice} do |m| m.verify_partial_doubles = true end }\n")
        status, out, err = Shop.sigfactory(dir, "facts")
        assert_equal 0, status, [out, err].join("\n---\n")
        rows = JSON.parse(File.read(File.join(dir, Sigfactory::Workspace::FACTS)))["test_libraries"]
        assert_equal choice == ":rspec", rows.flat_map { _1.fetch("modules") }.include?("RSpec::Mocks::ExampleMethods"), rows.map { _1.except("outside") }.inspect
      end
    end
  end

  # Every matcher and mock the spec calls passes; the one missing name is
  # refused. Where a file names another mock framework, the mocks are not
  # mixed in, and each call of them is refused.
  def test_the_groups_answer_the_matchers_and_the_mocks
    [nil, "RSpec.configure do |config|\n  config.mock_with :mocha\nend\n"].each do |config|
      Dir.mktmpdir do |dir|
        Shop.copy(dir, database: true)
        File.write(File.join(dir, "Steepfile"), File.read(File.join(dir, "Steepfile")).sub(/^(  check .*)$/) { "#{$1}, \"spec\"" })
        FileUtils.mkdir_p(File.join(dir, "spec/models"))
        File.write(File.join(dir, "spec/models/order_spec.rb"), SPEC)
        File.write(File.join(dir, "spec/rails_helper.rb"), "require \"rspec/expectations\"\nrequire \"rspec/mocks\"\n")
        File.write(File.join(dir, "spec/spec_helper.rb"), config) if config
        File.write(File.join(dir, "sig/rspec.rbs"), <<~RBS)
          module RSpec
            def self.describe: (*untyped) ?{ () -> untyped } -> untyped
            def self.configure: () { (untyped) -> untyped } -> untyped
          end
        RBS
        _, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
        names = out.lines.grep(%r{\Aspec/}).map { _1[/does not have method `([^`]+)`/, 1] }
        assert_equal config ? %w[allow receive no_such_helper] : %w[no_such_helper], names, [out, err].join("\n---\n")
      end
    end
  end

  # A request group answers what an integration test answers: the
  # requests, the response, and the route helpers through its runner. A
  # controller group answers the requests of a controller test, which a
  # concern of its group module brings in.
  def test_the_request_and_controller_groups_answer_their_test_methods
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), File.read(File.join(dir, "Steepfile")).sub(/^(  check .*)$/) { "#{$1}, \"spec\"" })
      # The shop has the gem, but normally does not load the engine.
      File.open(File.join(dir, "config/application.rb"), "a") { _1.puts 'require "action_mailbox"' }
      %w[requests controllers mailboxes helpers models].each { FileUtils.mkdir_p(File.join(dir, "spec", _1)) }
      File.write(File.join(dir, "spec/rails_helper.rb"), "require \"rspec/rails\"\nRSpec.configure do |config|\n  config.infer_spec_type_from_file_location!\nend\n")
      FileUtils.mkdir_p(File.join(dir, "app/helpers"))
      File.write(File.join(dir, "app/helpers/parcel_helper.rb"), "module ParcelHelper\n  def parcel_label = 'parcel'\nend\n")
      File.write(File.join(dir, "spec/models/parcel_spec.rb"), <<~RUBY)
        RSpec.describe Order do
          it "has a name" do
            assert true
          end
        end
        RSpec.describe "mail", type: :mailbox do
          it "does not have the model assertion adapter" do
            assert true
          end
        end
      RUBY
      File.write(File.join(dir, "spec/helpers/parcel_helper_spec.rb"), <<~RUBY)
        RSpec.describe ParcelHelper do
          it "names a parcel" do
            parcel_label
            order_path(1)
          end
        end
        RSpec.describe "another helper" do
          it "does not include the parcel helper" do
            parcel_label
          end
        end
      RUBY
      File.write(File.join(dir, "spec/mailboxes/parcel_mailbox_spec.rb"), <<~RUBY)
        RSpec.describe "parcel" do
          it "delivers" do
            expect(process({})).to have_been_delivered
            expect(process({})).not_to have_bounced
          end
        end
      RUBY
      File.write(File.join(dir, "spec/requests/orders_spec.rb"), <<~RUBY)
        RSpec.describe "orders" do
          it "shows" do
            get order_path(1)
            flash
            session
            process :get, order_path(1)
            expect(response.status).to eq(200)
            no_such_helper
          end
        end
      RUBY
      File.write(File.join(dir, "spec/controllers/orders_controller_spec.rb"), <<~RUBY)
        RSpec.describe "orders controller" do
          it "shows" do
            get :show, params: { id: 1 }
            expect(response).to be_successful
            flash
          end
        end
      RUBY
      File.write(File.join(dir, "sig/rspec.rbs"), <<~RBS)
        module RSpec
          def self.describe: (*untyped) ?{ () -> untyped } -> untyped
          def self.configure: () { (untyped) -> untyped } -> untyped
        end
      RBS
      _, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      names = out.lines.grep(%r{\Aspec/}).map { _1[/does not have method `([^`]+)`/, 1] }
      assert_equal %w[assert no_such_helper parcel_label], names.sort, [out, err].join("\n---\n")
      assert_match(%r{^spec/models/parcel_spec.rb:8:.*`assert`}, out)
      assert_match(%r{^spec/helpers/parcel_helper_spec.rb:9:.*`parcel_label`}, out)
    end
  end

# A module the boot loaded answers with the first require of a helper,
# as with a gem of the test group that Bundler.require loads.
def test_a_module_the_boot_loaded_answers_with_the_first_require
  Dir.mktmpdir do |dir|
    Shop.copy(dir, database: true)
    File.write(File.join(dir, "config/initializers/matchers.rb"), "require \"rspec/expectations\"\nrequire \"rspec/mocks\"\n")
    File.write(File.join(dir, "spec/rails_helper.rb").tap { FileUtils.mkdir_p(File.dirname(_1)) }, "require \"rspec/rails\"\n")
    status, out, err = Shop.sigfactory(dir, "facts")
    assert_equal 0, status, [out, err].join("\n---\n")
    rows = JSON.parse(File.read(File.join(dir, Sigfactory::Workspace::FACTS)))["test_libraries"]
    assert_equal({ "rspec/rails" => %w[RSpec::Matchers RSpec::Mocks::ExampleMethods] },
                 rows.filter_map { [_1["feature"], _1["modules"]] if _1["gem"] == "rspec-rails" }.to_h)
  end
end
  # RSpec's dynamic matchers: a name whose predicate a method holds, an
  # enum value's here, passes on the groups; a misspelled one is refused.
  # The names come from the checked files on each run, so a frozen check
  # reads the decisions that `rbs` kept for them.
  def test_the_dynamic_matchers_of_a_known_predicate_pass
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), File.read(File.join(dir, "Steepfile")).sub(/^(  check .*)$/) { "#{$1}, \"spec\"" })
      FileUtils.mkdir_p(File.join(dir, "spec/models"))
      File.write(File.join(dir, "spec/models/order_spec.rb"), <<~SPEC)
        RSpec.describe Order do
          it "reads the dynamic matchers" do
            order = Order.new
            expect(order).to be_paid
            expect(order).to be_a_pending
            expect(order).to be_shiped
          end
        end
      SPEC
      File.write(File.join(dir, "spec/rails_helper.rb"), "require \"rspec/expectations\"\n")
      File.write(File.join(dir, "sig/rspec.rbs"), <<~RBS)
        module RSpec
          def self.describe: (*untyped) ?{ () -> untyped } -> untyped
        end
      RBS
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")
      _, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      names = out.lines.grep(%r{\Aspec/}).map { _1[/does not have method `([^`]+)`/, 1] }
      assert_equal %w[be_shiped], names, [out, err].join("\n---\n")
      status, out, err = Shop.sigfactory(dir, "check", "--frozen", "--no-baseline")
      assert_equal names, out.lines.grep(%r{\Aspec/}).map { _1[/does not have method `([^`]+)`/, 1] }, [status, out, err].join("\n---\n")
    end
  end

  # A class or module the checked code names that answers only once a
  # test helper requires its file goes into the signatures with its
  # methods, as Capybara::DSL does where a helper requires capybara/rails
  # and includes it in a test class. A test library module that no spec
  # group includes stays out.
  def test_a_name_a_helper_require_defines_reaches_the_tests
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      helper = File.join(dir, "test/test_helper.rb")
      File.write(helper, File.read(helper).sub("require \"rails/test_help\"\n", "require \"rails/test_help\"\nrequire \"rspec/expectations\"\n") +
                         "\nmodule ActiveSupport\n  class TestCase\n    include RSpec::Matchers\n  end\nend\n")
      FileUtils.mkdir_p(File.join(dir, "test/models"))
      File.write(File.join(dir, "test/models/matched_test.rb"), <<~TEST)
        require "test_helper"

        class MatchedTest < ActiveSupport::TestCase
          test "matches" do
            expect(regular.name).to eq("aki")
            no_such_helper
          end
        end
      TEST
      _, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      names = out.lines.grep(%r{\Atest/models/matched_test}).map { _1[/does not have method `([^`]+)`/, 1] }
      assert_equal %w[no_such_helper], names, [out, err].join("\n---\n")
      rows = JSON.parse(File.read(File.join(dir, Sigfactory::Workspace::FACTS)))["test_libraries"]
      row = rows.find { _1["feature"] == "rspec/expectations" }
      assert_includes row["named"].map { _1.dig("namespace", "name") }, "RSpec::Matchers"
    end
  end
end

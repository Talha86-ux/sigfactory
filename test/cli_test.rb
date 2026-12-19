# frozen_string_literal: true

require "test_helper"

# exe/sigfactory in a copy of the shop whose committed facts are fresh, so no
# command here boots the app.
class CLITest < Minitest::Test
  def in_copy
    Dir.mktmpdir { yield Shop.copy(_1) }
  end

  def test_roots_count_each_call_in_the_receiver_chain_once
    in_copy do |dir|
      File.write(File.join(dir, "app/parcel.rb"), "class Parcel\n  def label(box)\n    box.wrap.print\n  end\nend\n")
      File.write(File.join(dir, "sig/parcel.rbs"), "class Parcel\n  def label: (untyped) -> untyped\nend\n")
      status, out, err = Shop.sigfactory(dir, "untyped", "--roots", "--json")
      assert_equal 0, status, err
      assert_includes err, "first untyped receiver"
      rows = out.lines.map { JSON.parse(_1) }
      row = rows.find { _1["root"].include?("Parcel") }
      assert_equal 2, row.fetch("count")
      assert_includes row.fetch("fix"), "sig/"
    end
  end

  def test_check_frozen_fails_when_a_model_changed_since_the_facts
    in_copy do |dir|
      File.write(File.join(dir, "app/models/order.rb"), "# a change\n", mode: "a")
      assert_equal [2, "", "sigfactory: app/models/order.rb changed since .sigfactory/facts.json was written; run sigfactory rbs\n"],
                   Shop.sigfactory(dir, "check", "--frozen")
    end
  end

  def test_check_frozen_fails_when_a_signature_was_edited_by_hand
    in_copy do |dir|
      File.write(File.join(dir, "sig/sigfactory/order.rbs"), "\n", mode: "a")
      assert_equal [2, "", "sigfactory: sig/sigfactory/order.rbs does not match .sigfactory/facts.json; run sigfactory rbs\n"],
                   Shop.sigfactory(dir, "check", "--frozen")
    end
  end

  def test_check_frozen_fails_when_one_of_the_apps_signature_files_changed
    in_copy do |dir|
      File.write(File.join(dir, "sig/order.rbs"), "\n", mode: "a")
      assert_equal [2, "", "sigfactory: sig/order.rbs changed since .sigfactory/facts.json was written; run sigfactory rbs\n"],
                   Shop.sigfactory(dir, "check", "--frozen")
    end
  end

  # Whether the app has what the signature names is something only a boot
  # can answer, and --frozen never boots.
  def test_check_frozen_fails_when_a_signature_names_what_the_facts_do_not_answer
    in_copy do |dir|
      File.write(File.join(dir, "sig/order.rbs"), "class Order\n  def summary: () -> String\n  def total: () -> Integer\nend\n")
      assert_equal [2, "", "sigfactory: sig/order.rbs:3 names Order#total, which .sigfactory/facts.json does not answer; run sigfactory rbs\n"],
                   Shop.sigfactory(dir, "check", "--frozen")
    end
  end

  # A signature file's findings go among what Steep says of the same file,
  # by line. The copy cannot boot, and needs not: the facts answer every
  # name the file declares.
  def test_check_puts_what_the_app_denies_among_steeps_diagnostics_by_line
    in_copy do |dir|
      FileUtils.rm(File.join(dir, "bin/rails"))
      signature = File.join(dir, "sig/checkout.rbs")
      public_initialize = File.read(signature).sub("  def initialize:", "  public def initialize:")
      denied = "sig/checkout.rbs:4:2: [error] The signature declares Checkout#initialize public, but the app's Checkout#initialize is private\n"
      File.write(signature, public_initialize.sub("-> Order\n", "-> Nope\n"))
      assert_equal [1, "#{denied}sig/checkout.rbs:5:60: [error] Cannot find type `Nope`\n", "2 diagnostics\n"],
                   Shop.sigfactory(dir, "check", "--no-baseline", "sig/checkout.rbs")
      File.write(signature, public_initialize.sub("  @customer: Customer\n", "  def largest: () -> Nope\n").sub("  def largest: () -> Money?\n", ""))
      assert_equal [1, "sig/checkout.rbs:2:21: [error] Cannot find type `Nope`\n#{denied}", "2 diagnostics\n"],
                   Shop.sigfactory(dir, "check", "--no-baseline", "sig/checkout.rbs")
    end
  end

  # What a signature file that does not parse declares cannot be known, so
  # sigfactory writes nothing rather than declare a member twice.
  def test_rbs_stops_on_an_app_signature_file_that_does_not_parse
    in_copy do |dir|
      File.write(File.join(dir, "sig/order.rbs"), "class Order\n  def summary: () ->\nend\n")
      FileUtils.rm(File.join(dir, "sig/sigfactory/order.rbs"))
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal [1, ""], [status, out]
      assert_match(%r{\Asigfactory: sig/order\.rbs does not parse: sig/order\.rbs:3:0\.\.\.3:3: Syntax error: }, err)
      refute File.exist?(File.join(dir, "sig/sigfactory/order.rbs"))
    end
  end

  def test_check_frozen_fails_without_facts
    in_copy do |dir|
      FileUtils.rm(File.join(dir, ".sigfactory/facts.json"))
      assert_equal [2, "", "sigfactory: .sigfactory/facts.json is missing; run sigfactory rbs\n"], Shop.sigfactory(dir, "check", "--frozen")
    end
  end

  def test_check_frozen_fails_on_facts_it_cannot_read
    in_copy do |dir|
      File.write(File.join(dir, ".sigfactory/facts.json"), %({"sigfactory": 0}))
      assert_equal [2, "", "sigfactory: .sigfactory/facts.json cannot be read (facts.sigfactory: format 0, but this sigfactory reads format 74); run sigfactory rbs\n"],
                   Shop.sigfactory(dir, "check", "--frozen")
    end
  end

  # The facts hold what Ruby itself defines where a library adds to it, so
  # facts of another Ruby are stale, and no input file says so.
  def test_check_frozen_fails_on_facts_that_another_ruby_wrote
    in_copy do |dir|
      path = File.join(dir, ".sigfactory/facts.json")
      File.write(path, File.read(path).sub(%("ruby": "#{Sigfactory::Inputs::RUBY}"), %("ruby": "3.3")))
      assert_equal [2, "", "sigfactory: .sigfactory/facts.json was written on Ruby 3.3, and this is Ruby #{Sigfactory::Inputs::RUBY}; run sigfactory rbs\n"],
                   Shop.sigfactory(dir, "check", "--frozen")
    end
  end

  def test_rbs_writes_only_what_is_missing
    in_copy do |dir|
      assert_equal [0, "", ""], Shop.sigfactory(dir, "rbs")
      FileUtils.rm(File.join(dir, "sig/sigfactory/gift_coupon.rbs"))
      File.write(File.join(dir, "sig/sigfactory/refund.rbs"), "")
      assert_equal [0, "wrote sig/sigfactory/gift_coupon.rbs\nremoved sig/sigfactory/refund.rbs\n", ""], Shop.sigfactory(dir, "rbs")
      assert_equal [0, "", ""], Shop.sigfactory(dir, "rbs")
    end
  end

  # The cache names library files by their place on this machine, so it
  # stays out of the app's history even though .sigfactory/ is committed.
  def test_rbs_keeps_its_library_cache_out_of_the_apps_history
    in_copy do |dir|
      system("git", "init", "--quiet", dir, exception: true)
      assert_equal [0, "", ""], Shop.sigfactory(dir, "rbs")
      assert File.file?(File.join(dir, ".sigfactory/cache/declarations.json"))
      listed, = Open3.capture2("git", "status", "--porcelain", "--untracked-files=all", chdir: dir)
      assert_includes listed, ".sigfactory/facts.json"
      refute_includes listed, ".sigfactory/cache/"
    end
  end

  # With no collection, no signature declares a class of Rails. The shop's
  # own entries come first, and the classes of each gem are counted after
  # them, unless --all asks for each.
  def test_untyped_lists_the_shops_own_entries_and_counts_the_classes_no_signature_declares
    in_copy do |dir|
      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal [0, ""], [status, err]
      assert_equal 130, out.lines.count { !_1.start_with?("  ") }
      refute_includes out, "ActiveRecord::Base methods:"
      assert_includes out, "Tracking::Carrier methods: the signatures the app reads do not declare Tracking::Carrier, so sigfactory writes its methods untyped, as the booted app reports them\n  fix: declare it in a signature file under sig/\n"
      assert out.end_with?(<<~TEXT), out
        activesupport: 52 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
        factory_bot: 10 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
        globalid: 2 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
        mail: 2 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
        rack: 6 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
        rack-session: 3 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
        rails-html-sanitizer: 2 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
        railties: 11 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
        sqlite3: 3 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
          sigfactory has no type of its own for them yet; sigfactory untyped --all lists each
      TEXT

      status, all, = Shop.sigfactory(dir, "untyped", "--all")
      assert_equal 0, status
      assert_equal 582, all.lines.count { !_1.start_with?("  ") }
      assert_includes all, "ActiveRecord::Base methods: the signatures the app reads do not declare ActiveRecord::Base, so sigfactory writes its methods untyped, as the booted app reports them (it comes from activerecord)\n"
      refute_includes all, "sigfactory untyped --all lists each"
      refute_match(/ReceiptMailer what its actions return/, out)
      assert_includes out, <<~TEXT
        Comment association commentable: a polymorphic association can hold a record of any model
        Comment delegate_missing_to commentable: the target is not an association to one model, so sigfactory cannot know the methods the model hands it, and a call to one is an error
          fix: declare the methods Comment hands to commentable in a signature file under sig/
        Comment::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on Comment::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        Coupon attribute code: UpcaseString is a type sigfactory does not know
          fix: add to config/sigfactory.rb: Sigfactory.attribute_type "UpcaseString", reads: <class a read returns>, writes: [<classes an assignment accepts>]
        Coupon::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on Coupon::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        Customer attribute preferences: a JSON column has no declared shape
          fix: give the attribute a type class of its own (attribute :preferences, YourType.new), then declare it in config/sigfactory.rb
        Customer attribute settings: a serialized column holds whatever its coder loads
        Customer store accessor theme: the store settings declares no type for its keys
      TEXT
    end
  end

  # The shop with a collection: the Rails signatures declare the classes,
  # and the list is what they leave out.
  def test_untyped_lists_each_entry_with_its_fix
    Shop::Collection.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, collection: true)
      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal [0, ""], [status, err]
      assert_equal <<~TEXT, out
        AbstractController::Base library methods: the library defines 3 methods on the class that its signature does not declare, so sigfactory writes them untyped, as the booted app reports them
          fix: add the missing methods to the library's signature
        ActionCable::Channel::Base library methods: the library defines 6 methods on the class that its signature does not declare, so sigfactory writes them untyped, as the booted app reports them
          fix: add the missing methods to the library's signature
        ActionCable::Connection::Base library methods: the library defines 6 methods on the class that its signature does not declare, so sigfactory writes them untyped, as the booted app reports them
          fix: add the missing methods to the library's signature
        ActionMailer::Base library methods: the library defines 86 methods on the class that its signature does not declare, so sigfactory writes them untyped, as the booted app reports them
          fix: add the missing methods to the library's signature
        ActionMailer::TrackedDelivery methods: the signatures the app reads do not declare ActionMailer::TrackedDelivery, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        ActionMailer::TrackedDelivery::ClassMethods methods: the signatures the app reads do not declare ActionMailer::TrackedDelivery::ClassMethods, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        ActionView::Base library methods: the library defines 42 methods on the class that its signature does not declare, so sigfactory writes them untyped, as the booted app reports them
          fix: add the missing methods to the library's signature
        ActiveModel::Errors method count_text: the app defines it on a library class, and sigfactory writes what the app defines untyped
        ActiveRecord::Base library methods: the library defines 34 methods on the class that its signature does not declare, so sigfactory writes them untyped, as the booted app reports them
          fix: add the missing methods to the library's signature
        ActiveSupport::CurrentAttributes library methods: the library defines 9 methods on the class that its signature does not declare, so sigfactory writes them untyped, as the booted app reports them
          fix: add the missing methods to the library's signature
        CGI::EscapeExt added methods: libraries add methods to Ruby's module, and no signature declares 5 of them, so sigfactory writes them untyped, as the booted app reports them
          fix: declare a method in one of the app's signature files to give it a type
        Comment association commentable: a polymorphic association can hold a record of any model
        Comment delegate_missing_to commentable: the target is not an association to one model, so sigfactory cannot know the methods the model hands it, and a call to one is an error
          fix: declare the methods Comment hands to commentable in a signature file under sig/
        Comment::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on Comment::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        Coupon attribute code: UpcaseString is a type sigfactory does not know
          fix: add to config/sigfactory.rb: Sigfactory.attribute_type "UpcaseString", reads: <class a read returns>, writes: [<classes an assignment accepts>]
        Coupon::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on Coupon::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        Customer attribute preferences: a JSON column has no declared shape
          fix: give the attribute a type class of its own (attribute :preferences, YourType.new), then declare it in config/sigfactory.rb
        Customer attribute settings: a serialized column holds whatever its coder loads
        Customer store accessor theme: the store settings declares no type for its keys
        Customer::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on Customer::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        Fiber added methods: libraries add methods to Ruby's class, and no signature declares 2 of them, so sigfactory writes them untyped, as the booted app reports them
          fix: declare a method in one of the app's signature files to give it a type
        GiftCoupon attribute code: UpcaseString is a type sigfactory does not know
          fix: add to config/sigfactory.rb: Sigfactory.attribute_type "UpcaseString", reads: <class a read returns>, writes: [<classes an assignment accepts>]
        GiftCoupon::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on GiftCoupon::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        Kernel added methods: libraries add methods to Ruby's module, and no signature declares 1 of them, so sigfactory writes them untyped, as the booted app reports them
          fix: declare a method in one of the app's signature files to give it a type
        LineItem::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on LineItem::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        OpenSSL::Random added methods: libraries add methods to Ruby's module, and no signature declares 1 of them, so sigfactory writes them untyped, as the booted app reports them
          fix: declare a method in one of the app's signature files to give it a type
        Order::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on Order::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        Rails::Application::Configuration options: Rails answers the options set on the configuration by method_missing, so sigfactory writes each untyped
        Report table reports: it does not exist in the database sigfactory read, so the class answers the query methods untyped and a record answers no column
          fix: create the table with a migration; sigfactory reads the app again when db/schema.rb changes
        Shop methods: the signatures the app reads do not declare Shop, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        Shop::Application methods: the signatures the app reads do not declare Shop::Application, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        String added methods: libraries add methods to Ruby's class, and no signature declares 3 of them, so sigfactory writes them untyped, as the booted app reports them
          fix: declare a method in one of the app's signature files to give it a type
        Thread added methods: libraries add methods to Ruby's class, and no signature declares 2 of them, so sigfactory writes them untyped, as the booted app reports them
          fix: declare a method in one of the app's signature files to give it a type
        Time added methods: libraries add methods to Ruby's class, and no signature declares 1 of them, so sigfactory writes them untyped, as the booted app reports them
          fix: declare a method in one of the app's signature files to give it a type
        Tracking methods from its library: the app opens Tracking, and its library defines 1 of its methods, which sigfactory writes untyped, as the booted app reports them
          fix: declare them in a signature file under sig/
        Tracking::Carrier methods: the signatures the app reads do not declare Tracking::Carrier, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        Tracking::LinkHelper methods: the signatures the app reads do not declare Tracking::LinkHelper, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        Tracking::Lookup methods: the signatures the app reads do not declare Tracking::Lookup, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        Tracking::Page methods: the signatures the app reads do not declare Tracking::Page, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        Tracking::Record methods: the signatures the app reads do not declare Tracking::Record, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        Tracking::Scan methods: the signatures the app reads do not declare Tracking::Scan, so sigfactory writes the methods its library defines untyped, around its columns and associations, as the booted app reports them
          fix: declare it in a signature file under sig/
        Tracking::Scan::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on Tracking::Scan::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        Tracking::Shipment methods: the signatures the app reads do not declare Tracking::Shipment, so sigfactory writes the methods its library defines untyped, around its columns and associations, as the booted app reports them
          fix: declare it in a signature file under sig/
        Tracking::Shipment::ActiveRecord_AssociationRelation methods delete_all, each, find_each, find_in_batches, first, first!, in_batches, last, last!, take, take!, update_all: a shipped contract types them on Tracking::Shipment::ActiveRecord_Relation, and no contract has read the association relation's answers, which load its records with a def of its own (exec_queries), so they stay untyped
        Tracking::Weight methods: the signatures the app reads do not declare Tracking::Weight, so sigfactory writes its methods untyped, as the booted app reports them
          fix: declare it in a signature file under sig/
        actionpack: 1 class or module that no signature the app reads declares, written untyped as the booted app reports them
        factory_bot: 10 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
        sqlite3: 2 classes and modules that no signature the app reads declares, written untyped as the booted app reports them
          sigfactory has no type of its own for them yet; sigfactory untyped --all lists each
      TEXT
    end
  end

  def test_untyped_json_prints_one_object_per_entry
    in_copy do |dir|
      _, out, = Shop.sigfactory(dir, "untyped", "--json")
      entries = out.lines.map { JSON.parse(_1) }
      assert_includes entries, { "owner" => "Comment", "subject" => "association commentable",
                                 "reason" => "a polymorphic association can hold a record of any model", "fix" => nil, "library" => nil }
      assert_includes entries, { "owner" => "ActiveRecord::Base", "subject" => "methods",
                                 "reason" => "the signatures the app reads do not declare ActiveRecord::Base, so sigfactory writes its methods untyped, as the booted app reports them (it comes from activerecord)",
                                 "fix" => nil, "library" => "activerecord" }
      assert_equal 582, entries.size
    end
  end

  def test_check_needs_a_steepfile
    in_copy do |dir|
      FileUtils.rm(File.join(dir, "Steepfile"))
      status, out, err = Shop.sigfactory(dir, "check")
      assert_equal [2, ""], [status, out]
      assert_equal "sigfactory: there is no Steepfile in #{File.realpath(dir)}\n", err.sub(dir, File.realpath(dir))
    end
  end

  def test_an_unknown_command_or_option_prints_the_usage
    in_copy do |dir|
      status, out, err = Shop.sigfactory(dir, "facts", "--frozen")
      assert_equal [2, ""], [status, out]
      assert_equal "sigfactory: invalid option: --frozen\n#{Sigfactory::CLI::USAGE}", err
      assert_equal [2, "", Sigfactory::CLI::USAGE], Shop.sigfactory(dir, "lint")
      assert_equal [2, "", Sigfactory::CLI::USAGE], Shop.exe(dir)
    end
  end

  def test_the_checker_is_the_one_the_environment_names
    named = { "scarp" => Sigfactory::ScarpProject, "steep" => Sigfactory::Project }[ENV[Sigfactory::ScarpProject::CHECKER]] or skip("no checker is named")
    assert_instance_of named, Sigfactory::Project.open(Shop::DIR)
  end
end

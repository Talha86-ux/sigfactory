# frozen_string_literal: true

require "test_helper"

# sigfactory owns sig/sigfactory/: it writes what the facts give, leaves a file
# that is already right untouched, and removes what the facts no longer give.
class WorkspaceTest < Minitest::Test
  def test_writing_twice_changes_nothing_the_second_time
    Dir.mktmpdir do |dir|
      workspace = Sigfactory::Workspace.new(dir)
      written = workspace.write_signatures(Shop.facts, Shop.declarations)
      assert_equal Sigfactory::Signatures.of(Shop.facts, Shop.declarations).keys.map { "sig/sigfactory/#{_1}" }, written
      assert_equal [], workspace.write_signatures(Shop.facts, Shop.declarations)
      assert_nil workspace.stale_signature(Shop.facts, Shop.declarations)
    end
  end

  # Ruby's default external encoding can be US-ASCII, as it is with LANG
  # unset; a label outside ASCII must still compare equal on the second run.
  def test_a_label_outside_ascii_is_written_once
    Dir.mktmpdir do |dir|
      order = Shop.facts.model("Order") or flunk
      attributes = order.attributes.map { _1.name == "note" ? _1.with(reads: %("済み"), writes: %("済み")) : _1 }
      facts = Shop.facts.with(models: Shop.facts.models.map { _1 == order ? order.with(attributes: attributes) : _1 })
      workspace = Sigfactory::Workspace.new(dir)
      assert_includes workspace.write_signatures(facts, Shop.declarations), "sig/sigfactory/order.rbs"
      assert_equal [], workspace.write_signatures(facts, Shop.declarations)
      assert_nil workspace.stale_signature(facts, Shop.declarations)
    end
  end

  def test_a_removed_class_takes_its_file_with_it
    Dir.mktmpdir do |dir|
      workspace = Sigfactory::Workspace.new(dir)
      workspace.write_signatures(Shop.facts, Shop.declarations)
      without = Shop.facts.with(models: Shop.facts.models.reject { _1.name == "GiftCoupon" },
                                namespaces: Shop.facts.namespaces.reject { _1.name == "GiftCoupon" })
      assert_equal "sig/sigfactory/gift_coupon.rbs", workspace.stale_signature(without, Shop.declarations)
      assert_equal ["sig/sigfactory/gift_coupon.rbs"], workspace.write_signatures(without, Shop.declarations)
      refute File.exist?(File.join(dir, "sig/sigfactory/gift_coupon.rbs"))
    end
  end

  # The text does not say whether a class the checked code defines is a
  # new one or one of a library that the code reopens, so the booted app
  # is asked about each that no signature declares, from the top. The
  # request follows from the files alone, whatever facts were read before.
  def test_the_booted_app_is_asked_about_each_class_the_checked_code_defines
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      workspace = Sigfactory::Workspace.new(dir)
      checked = Sigfactory::Project.open(dir).checked_files
      read = -> { Sigfactory::Declarations.read(dir, Sigfactory::Project.open(dir).libraries("sig/sigfactory/x.rbs")) }
      asked = -> { workspace.unknown_references(checked, read.call) }
      opened = -> { asked.call.select { _1.path.start_with?("::") } }
      assert_equal [[]], opened.call.map(&:nesting).uniq
      assert_equal %w[::Customer ::OrderTest ::SupportNote], opened.call.map(&:path) & %w[::Customer ::OrderTest ::SupportNote]

      Probe.write(dir, "sig/order_test.rbs", "class OrderTest\nend\n")
      assert_equal %w[::Customer ::SupportNote], opened.call.map(&:path) & %w[::Customer ::OrderTest ::SupportNote]
    end
  end

  # The shop's Steepfile checks its tests, which the autoloaders never
  # load, and its overrides, which they ignore, so sigfactory reads them from
  # source on every run, and a changed test makes its signature stale
  # without a new read of the app. Of the code they load, only a file with
  # a private constant is read, for that constant alone.
  def test_the_checked_code_the_autoloaders_do_not_load_is_read_from_its_source
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      workspace = Sigfactory::Workspace.new(dir)
      checked = Sigfactory::Project.open(dir).checked_files
      assert_equal %w[app/models/order.rb test/models/order_test.rb], checked & %w[app/models/order.rb test/models/order_test.rb]
      outlines = workspace.outlines(Shop.facts, checked)
      assert_equal %w[ActiveSupport ActiveSupport::TestCase BlankErrors DistinctMessages ErrorSummary ListSentence OrderTest ParcelLabel ReceiptFooter ReceiptPrinter ReceiptStamp SupportNote], outlines.map(&:name).sort
      label = outlines.find { _1.name == "ParcelLabel" }
      assert_equal [[], %w[PREFIX], []], [label.constants, label.private_constants, label.defined_methods]
      declared = Sigfactory::Declarations.read(dir, Shop.project(dir).libraries("sig/sigfactory/x.rbs"))
      calls = workspace.module_calls(checked)
      assert_nil workspace.stale_signature(Shop.facts, declared, outlines, calls:)
      # The overrides mix SupportNote into two of Active Record's errors,
      # so its self is the error class they share.
      assert_equal "module ::SupportNote : ::ActiveRecord::ActiveRecordError",
                   File.read(File.join(dir, "sig/sigfactory/support_note.rbs")).lines[1].chomp

      printer = File.join(dir, "test/support/receipt_printer.rb")
      File.write(printer, File.read(printer).sub("class ReceiptPrinter\n", "class ReceiptPrinter\n  def footer = \"thanks\"\n"))
      edited = workspace.outlines(Shop.facts, checked)
      assert_equal "sig/sigfactory/receipt_printer.rbs", workspace.stale_signature(Shop.facts, declared, edited, calls:)
      assert_equal ["sig/sigfactory/receipt_printer.rbs"], workspace.write_signatures(Shop.facts, declared, edited, calls:)
      assert_includes File.read(File.join(dir, "sig/sigfactory/receipt_printer.rbs")), "  def footer: () ?{ (?) -> untyped } -> untyped\n"
    end
  end

  def test_a_hand_edit_is_stale_and_is_written_over
    Dir.mktmpdir do |dir|
      workspace = Sigfactory::Workspace.new(dir)
      workspace.write_signatures(Shop.facts, Shop.declarations)
      File.write(File.join(dir, "sig/sigfactory/order.rbs"), "class ::Order\nend\n")
      File.write(File.join(dir, "sig/sigfactory/stray.rbs"), "")
      assert_equal "sig/sigfactory/order.rbs", workspace.stale_signature(Shop.facts, Shop.declarations)
      assert_equal %w[sig/sigfactory/order.rbs sig/sigfactory/stray.rbs], workspace.write_signatures(Shop.facts, Shop.declarations)
      assert_nil workspace.stale_signature(Shop.facts, Shop.declarations)
    end
  end

  def test_the_facts_name_the_input_that_changed
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      workspace = Sigfactory::Workspace.new(dir)
      assert_nil workspace.changed_input(Shop.facts)
      File.write(File.join(dir, "app/models/refund.rb"), "class Refund < ApplicationRecord\nend\n")
      assert_equal "app/models/refund.rb", workspace.changed_input(Shop.facts)
      FileUtils.rm(File.join(dir, "app/models/refund.rb"))
      FileUtils.rm(File.join(dir, "config/sigfactory.rb"))
      assert_equal "config/sigfactory.rb", workspace.changed_input(Shop.facts)
      FileUtils.cp(File.join(Shop::DIR, "config/sigfactory.rb"), File.join(dir, "config"))
      File.write(File.join(dir, "db/schema.rb"), "\n", mode: "a")
      assert_equal "db/schema.rb", workspace.changed_input(Shop.facts)
    end
  end

  # Every file the autoloaders load is an input, and so is each file the
  # boot runs and each of the app's own signature files; sigfactory's own
  # output is not. An initializer is no autoloaded file.
  def test_the_inputs_are_the_autoloaded_files_the_boot_and_the_apps_signatures
    files = Shop.facts.inputs.files.keys
    assert_includes files, "app/services/payments/declined.rb"
    assert_includes files, "app/models/concerns/labelled.rb"
    assert_includes files, "sig/shipping_quote.rbs"
    assert_includes files, "config/initializers/errors_count.rb"
    assert_includes files, "config/environment.rb"
    assert_equal [], files.grep(%r{\Asig/sigfactory/})
    refute Shop.facts.inputs.autoloaded?("config/initializers/errors_count.rb")
    assert Shop.facts.inputs.autoloaded?("app/services/payments/declined.rb")
  end

  # A file the boot required is named by its path, so it is an input but
  # lies in no directory the app autoloads from.
  def test_a_required_file_is_an_input_and_not_autoloaded
    inputs = Sigfactory::Inputs.new(digest: "0" * 64, patterns: [*Sigfactory::Inputs::FACTS, "app/models/**/*.rb", "lib/loud.rb"], files: {})
    refute inputs.autoloaded?("lib/loud.rb")
    assert inputs.autoloaded?("app/models/order.rb")
  end

  # Rails loads an initializer on every boot, so a new one changes the
  # facts: sigfactory rbs reads the app again and sees what it does.
  def test_a_new_initializer_reads_the_app_again
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      workspace = Sigfactory::Workspace.new(dir)
      FileUtils.mkdir_p(File.join(dir, "lib"))
      File.write(File.join(dir, "lib/loud.rb"), "module Loud\n  def load(&block) = super\nend\n")
      File.write(File.join(dir, "config/initializers/loud.rb"), <<~RUBY2)
        require Rails.root.join("lib/loud").to_s
        ActiveSupport.on_load(:active_record) { ActiveRecord::Relation.prepend(Loud) }
      RUBY2
      assert_equal "config/initializers/loud.rb", workspace.changed_input(Shop.facts)
      assert_equal 0, Shop.sigfactory(dir, "rbs").first
      facts = workspace.facts or flunk("no facts")
      assert_equal ["Loud"], facts.outside&.find { _1.namespace.name == "ActiveRecord::Relation" }&.namespace&.prepends
      assert_includes facts.inputs.files.keys, "lib/loud.rb"
      File.write(File.join(dir, "lib/loud.rb"), "\n", mode: "a")
      assert_equal "lib/loud.rb", workspace.changed_input(facts)
    end
  end

  # A change to one of the app's signature files changes what sigfactory
  # writes, not what the app holds, so the facts stand without a boot: the
  # copy has no bin/rails to boot with.
  # The answers keep only what the signatures still ask for, as a boot
  # with them would.
  def test_a_changed_signature_file_refreshes_the_facts_without_a_boot
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      FileUtils.rm(File.join(dir, "bin/rails"))
      workspace = Sigfactory::Workspace.new(dir)
      File.write(File.join(dir, "sig/order.rbs"), "class Order\nend\n")
      assert_equal "sig/order.rbs", workspace.changed_input(Shop.facts)
      facts = workspace.fresh_facts(Sigfactory::Declarations.read(dir, []), libraries: false)
      assert_equal Shop.facts.namespaces, facts.namespaces
      assert_equal [{ "summary" => Shop.facts.answers.find { _1.name == "Order" }&.instance_methods&.fetch("summary") }, {}],
                   [Shop.facts, facts].map { |each| each.answers.find { _1.name == "Order" }&.instance_methods }
      assert_nil workspace.changed_input(facts)
      File.write(File.join(dir, "app/services/shipping_quote.rb"), "\n", mode: "a")
      assert_raises(Sigfactory::Workspace::BootFailed) { workspace.fresh_facts(Sigfactory::Declarations.read(dir, []), libraries: false) }
    end
  end

  # The facts cannot say what the app answers about a name they were not
  # asked about, so a signature that names one boots the app again.
  def test_a_signature_that_names_something_new_boots_the_app
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      FileUtils.rm(File.join(dir, "bin/rails"))
      workspace = Sigfactory::Workspace.new(dir)
      File.write(File.join(dir, "sig/order.rbs"), "class Order\n  def summary: () -> String\n  def total: () -> Integer\nend\n")
      declared = Sigfactory::Declarations.read(dir, [])
      claims = declared.claims
      assert_equal ["Order#total", Sigfactory::FalseSignatures::Place.new(path: "sig/order.rbs", line: 3, column: 2)], claims.unanswered(Shop.facts.answers)
      assert_raises(Sigfactory::Workspace::BootFailed) { workspace.fresh_facts(declared, libraries: false) }
    end
  end
end

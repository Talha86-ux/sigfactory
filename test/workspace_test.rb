# frozen_string_literal: true

require "test_helper"

# railscan owns sig/railscan/: it writes what the facts give, leaves a file
# that is already right untouched, and removes what the facts no longer give.
class WorkspaceTest < Minitest::Test
  def test_writing_twice_changes_nothing_the_second_time
    Dir.mktmpdir do |dir|
      workspace = Railscan::Workspace.new(dir)
      written = workspace.write_signatures(Shop.facts, Shop.declarations)
      assert_equal Railscan::Signatures.of(Shop.facts, Shop.declarations).keys.map { "sig/railscan/#{_1}" }, written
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
      workspace = Railscan::Workspace.new(dir)
      assert_includes workspace.write_signatures(facts, Shop.declarations), "sig/railscan/order.rbs"
      assert_equal [], workspace.write_signatures(facts, Shop.declarations)
      assert_nil workspace.stale_signature(facts, Shop.declarations)
    end
  end

  def test_a_removed_class_takes_its_file_with_it
    Dir.mktmpdir do |dir|
      workspace = Railscan::Workspace.new(dir)
      workspace.write_signatures(Shop.facts, Shop.declarations)
      without = Shop.facts.with(models: Shop.facts.models.reject { _1.name == "GiftCoupon" },
                                namespaces: Shop.facts.namespaces.reject { _1.name == "GiftCoupon" })
      assert_equal "sig/railscan/gift_coupon.rbs", workspace.stale_signature(without, Shop.declarations)
      assert_equal ["sig/railscan/gift_coupon.rbs"], workspace.write_signatures(without, Shop.declarations)
      refute File.exist?(File.join(dir, "sig/railscan/gift_coupon.rbs"))
    end
  end

  # The shop's Steepfile checks its tests, which the autoloaders never
  # load, and its overrides, which they ignore, so railscan reads them from
  # source on every run, and a changed test makes its signature stale
  # without a new read of the app. Of the code they load, only a file with
  # a private constant is read, for that constant alone.
  def test_the_checked_code_the_autoloaders_do_not_load_is_read_from_its_source
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      workspace = Railscan::Workspace.new(dir)
      checked = Railscan::Project.open(dir).checked_files
      assert_equal %w[app/models/order.rb test/models/order_test.rb], checked & %w[app/models/order.rb test/models/order_test.rb]
      outlines = workspace.outlines(Shop.facts, checked)
      assert_equal %w[ActiveSupport ActiveSupport::TestCase BlankErrors DistinctMessages ErrorSummary ListSentence OrderTest ParcelLabel ReceiptFooter ReceiptPrinter ReceiptStamp SupportNote], outlines.map(&:name).sort
      label = outlines.find { _1.name == "ParcelLabel" }
      assert_equal [[], %w[PREFIX], []], [label.constants, label.private_constants, label.defined_methods]
      declared = Railscan::Declarations.read(dir, Railscan::Project.open(dir).libraries("sig/railscan/x.rbs"))
      assert_nil workspace.stale_signature(Shop.facts, declared, outlines)
      # The overrides mix SupportNote into two of Active Record's errors,
      # so its self is the error class they share.
      assert_equal "module ::SupportNote : ::ActiveRecord::ActiveRecordError",
                   File.read(File.join(dir, "sig/railscan/support_note.rbs")).lines[1].chomp

      printer = File.join(dir, "test/support/receipt_printer.rb")
      File.write(printer, File.read(printer).sub("class ReceiptPrinter\n", "class ReceiptPrinter\n  def footer = \"thanks\"\n"))
      edited = workspace.outlines(Shop.facts, checked)
      assert_equal "sig/railscan/receipt_printer.rbs", workspace.stale_signature(Shop.facts, declared, edited)
      assert_equal ["sig/railscan/receipt_printer.rbs"], workspace.write_signatures(Shop.facts, declared, edited)
      assert_includes File.read(File.join(dir, "sig/railscan/receipt_printer.rbs")), "  def footer: () ?{ (?) -> untyped } -> untyped\n"
    end
  end

  def test_a_hand_edit_is_stale_and_is_written_over
    Dir.mktmpdir do |dir|
      workspace = Railscan::Workspace.new(dir)
      workspace.write_signatures(Shop.facts, Shop.declarations)
      File.write(File.join(dir, "sig/railscan/order.rbs"), "class ::Order\nend\n")
      File.write(File.join(dir, "sig/railscan/stray.rbs"), "")
      assert_equal "sig/railscan/order.rbs", workspace.stale_signature(Shop.facts, Shop.declarations)
      assert_equal %w[sig/railscan/order.rbs sig/railscan/stray.rbs], workspace.write_signatures(Shop.facts, Shop.declarations)
      assert_nil workspace.stale_signature(Shop.facts, Shop.declarations)
    end
  end

  def test_the_facts_name_the_input_that_changed
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      workspace = Railscan::Workspace.new(dir)
      assert_nil workspace.changed_input(Shop.facts)
      File.write(File.join(dir, "app/models/refund.rb"), "class Refund < ApplicationRecord\nend\n")
      assert_equal "app/models/refund.rb", workspace.changed_input(Shop.facts)
      FileUtils.rm(File.join(dir, "app/models/refund.rb"))
      FileUtils.rm(File.join(dir, "config/railscan.rb"))
      assert_equal "config/railscan.rb", workspace.changed_input(Shop.facts)
      FileUtils.cp(File.join(Shop::DIR, "config/railscan.rb"), File.join(dir, "config"))
      File.write(File.join(dir, "db/schema.rb"), "\n", mode: "a")
      assert_equal "db/schema.rb", workspace.changed_input(Shop.facts)
    end
  end

  # Every file the autoloaders load is an input, and so is each of the
  # app's own signature files; railscan's own output is not.
  def test_the_inputs_are_the_autoloaded_files_and_the_apps_signatures
    files = Shop.facts.inputs.files.keys
    assert_includes files, "app/services/payments/declined.rb"
    assert_includes files, "app/models/concerns/labelled.rb"
    assert_includes files, "sig/shipping_quote.rbs"
    assert_equal [], files.grep(%r{\Asig/railscan/})
    assert_equal [], files.grep(%r{\Aconfig/initializers/})
  end

  # A change to one of the app's signature files changes what railscan
  # writes, not what the app holds, so the facts stand without a boot: the
  # copy has no bin/rails to boot with.
  # The answers keep only what the signatures still ask for, as a boot
  # with them would.
  def test_a_changed_signature_file_refreshes_the_facts_without_a_boot
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      FileUtils.rm(File.join(dir, "bin/rails"))
      workspace = Railscan::Workspace.new(dir)
      File.write(File.join(dir, "sig/order.rbs"), "class Order\nend\n")
      assert_equal "sig/order.rbs", workspace.changed_input(Shop.facts)
      facts = workspace.fresh_facts(Railscan::Declarations.read(dir, []), libraries: false)
      assert_equal Shop.facts.namespaces, facts.namespaces
      assert_equal [{ "summary" => Shop.facts.answers.find { _1.name == "Order" }&.instance_methods&.fetch("summary") }, {}],
                   [Shop.facts, facts].map { |each| each.answers.find { _1.name == "Order" }&.instance_methods }
      assert_nil workspace.changed_input(facts)
      File.write(File.join(dir, "app/services/shipping_quote.rb"), "\n", mode: "a")
      assert_raises(Railscan::Workspace::BootFailed) { workspace.fresh_facts(Railscan::Declarations.read(dir, []), libraries: false) }
    end
  end

  # The facts cannot say what the app answers about a name they were not
  # asked about, so a signature that names one boots the app again.
  def test_a_signature_that_names_something_new_boots_the_app
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      FileUtils.rm(File.join(dir, "bin/rails"))
      workspace = Railscan::Workspace.new(dir)
      File.write(File.join(dir, "sig/order.rbs"), "class Order\n  def summary: () -> String\n  def total: () -> Integer\nend\n")
      declared = Railscan::Declarations.read(dir, [])
      claims = declared.claims
      assert_equal ["Order#total", Railscan::FalseSignatures::Place.new(path: "sig/order.rbs", line: 3, column: 2)], claims.unanswered(Shop.facts.answers)
      assert_raises(Railscan::Workspace::BootFailed) { workspace.fresh_facts(declared, libraries: false) }
    end
  end
end

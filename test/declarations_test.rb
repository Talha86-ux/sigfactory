# frozen_string_literal: true

require "test_helper"

# The library signatures are the slow part of reading what is declared, and
# they change only when a file the loaders read changes. A cache keyed by
# those files stands in for them, and never for anything else.
class DeclarationsTest < Minitest::Test
  STEEPFILE = <<~RUBY
    target :app do
      signature "sig"
      check "app"
    end
  RUBY

  SOURCE = <<~YAML
    source:
      type: git
      name: ruby/gem_rbs_collection
      revision: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
      remote: https://example.invalid/collection.git
      repo_dir: gems
  YAML

  # A collection of one invented gem in two versions, and a lock that picks
  # one of them, as `rbs collection install` leaves it: each version beside
  # the metadata Steep checks it against.
  def collection(dir, version)
    { "1.0" => "class LanternLedger\n  def total: () -> Integer\nend\n",
      "2.0" => "class LanternLedger\n  def balance: () -> Integer\nend\n" }.each do |number, rbs|
      Probe.write(dir, ".gem_rbs_collection/lantern_ledger/#{number}/lantern_ledger.rbs", rbs)
      Probe.write(dir, ".gem_rbs_collection/lantern_ledger/#{number}/.rbs_meta.yaml", "name: lantern_ledger\nversion: '#{number}'\n#{SOURCE}")
    end
    Probe.write(dir, "rbs_collection.yaml", "sources: []\npath: .gem_rbs_collection\n")
    lock(dir, version)
    Probe.write(dir, "Steepfile", STEEPFILE)
    Probe.write(dir, "sig/app.rbs", "class Shelf\nend\n")
  end

  def lock(dir, version)
    gem = "- name: lantern_ledger\n  version: '#{version}'\n#{SOURCE.gsub(/^/, "  ")}"
    Probe.write(dir, "rbs_collection.lock.yaml", "---\npath: \".gem_rbs_collection\"\ngems:\n#{gem}")
  end

  def read(dir, cache: File.join(dir, ".sigfactory/cache/declarations.json"))
    libraries = Sigfactory::Project.open(dir).libraries("sig/sigfactory/x.rbs")
    Sigfactory::Declarations.read(dir, libraries, cache: cache)
  end

  # What the loaders' own walk gives, added in the order it gives it: the
  # app's files first, then each library file.
  def walked(dir, libraries)
    declarations = Sigfactory::Declarations.new
    Sigfactory::Declarations.app_files(dir).each do |path|
      buffer = RBS::Buffer.new(name: Pathname(path), content: File.read(File.join(dir, path), encoding: "UTF-8"))
      directives, decls = Sigfactory::Declarations.parse(buffer)
      declarations.add(decls, app: true, directives: !directives.empty?)
    end
    libraries.each { |loader| loader.each_signature { |_s, _p, _b, decls, _d| declarations.add(decls) } }
    declarations
  end

  def test_the_cache_holds_what_the_loaders_read
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      libraries = Sigfactory::Project.open(dir).libraries("sig/sigfactory/x.rbs")
      expected = walked(dir, libraries)
      cache = File.join(dir, ".sigfactory/cache/declarations.json")
      # Thousands of classes: a failure names the read, not its contents.
      assert expected == Sigfactory::Declarations.read(dir, libraries), "a read without the cache differs"
      assert expected == Sigfactory::Declarations.read(dir, libraries, cache: cache), "the read that wrote the cache differs"
      assert File.file?(cache)
      assert expected == Sigfactory::Declarations.read(dir, libraries, cache: cache), "the read from the cache differs"
    end
  end

  def test_a_read_with_the_same_files_takes_the_cache
    Dir.mktmpdir do |dir|
      collection(dir, "1.0")
      read(dir)
      cache = File.join(dir, ".sigfactory/cache/declarations.json")
      written = JSON.parse(File.read(cache, encoding: "UTF-8"))
      written["entries"]["LanternLedger"]["members"] << %w[instance planted]
      File.write(cache, JSON.generate(written))
      assert read(dir).member?("LanternLedger", :instance, "planted")
    end
  end

  # A type alias is a member of the class or module it is written in, so
  # sigfactory names it only where a signature has it. The cache keeps it
  # as it keeps a method. An alias at the top level belongs to none.
  def test_a_type_alias_is_a_member_of_where_it_is_written
    Dir.mktmpdir do |dir|
      collection(dir, "1.0")
      Probe.write(dir, ".gem_rbs_collection/lantern_ledger/1.0/entries.rbs",
                  "class LanternLedger\n  type entry = Integer\n  module Pages\n    type t = String\n  end\nend\ntype loose = Symbol\n")
      2.times do
        declared = read(dir)
        assert declared.member?("LanternLedger", :type, "entry")
        assert declared.member?("LanternLedger::Pages", :type, "t")
        refute declared.member?("LanternLedger", :type, "t")
        refute declared.member?("LanternLedger", :instance, "entry")
        refute declared.declared?("loose")
      end
    end
  end

  def test_a_changed_lock_reads_the_libraries_again
    Dir.mktmpdir do |dir|
      collection(dir, "1.0")
      assert read(dir).member?("LanternLedger", :instance, "total")
      lock(dir, "2.0")
      declared = read(dir)
      assert declared.member?("LanternLedger", :instance, "balance")
      refute declared.member?("LanternLedger", :instance, "total")
    end
  end

  def test_a_changed_library_file_reads_the_libraries_again
    Dir.mktmpdir do |dir|
      collection(dir, "1.0")
      read(dir)
      Probe.write(dir, ".gem_rbs_collection/lantern_ledger/1.0/lantern_ledger.rbs", "class LanternLedger\n  def due: () -> Integer\nend\n")
      declared = read(dir)
      assert declared.member?("LanternLedger", :instance, "due")
      refute declared.member?("LanternLedger", :instance, "total")
    end
  end

  # The app's own files are read every time, and win over nothing in the
  # cache: a class the app declares is declared whatever the cache holds.
  def test_the_apps_own_files_are_never_cached
    Dir.mktmpdir do |dir|
      collection(dir, "1.0")
      refute read(dir).declared?("Crate")
      Probe.write(dir, "sig/app.rbs", "class Crate\nend\n")
      declared = read(dir)
      assert declared.declared?("Crate")
      refute declared.declared?("Shelf")
    end
  end

  def test_a_cache_that_does_not_parse_is_read_again
    Dir.mktmpdir do |dir|
      collection(dir, "1.0")
      Probe.write(dir, ".sigfactory/cache/declarations.json", "{")
      assert read(dir).member?("LanternLedger", :instance, "total")
      assert_equal "*\n", File.read(File.join(dir, ".sigfactory/cache/.gitignore"))
    end
  end
end

# What the app's own signature files claim, read as RBS reads them: names
# resolved through the declarations around them, visibility by the
# sections and RBS's own rules, and each claim at the place it is written.
class DeclarationsClaimsTest < Minitest::Test
  CRATE = <<~RBS
    class Crate < Box
      include Stackable
      include _Countable
      extend Ordering
      SIZES: Array[Integer]
      attr_reader label: String
      attr_accessor weight: Integer
      def initialize: (String label) -> void
      def fill: (Integer count, ?String note, *Integer more, size: Integer, ?color: String, **untyped) -> void
              | (?) -> void
      def self.stack: () -> Crate
      def self?.measure: (Integer) -> Integer
      alias tag label
      private
      def seal: () -> void
      public def open: () -> void

      class Lid < Box
      end
    end
    module Stackable end
    module Ordering end
    class Box end
    class Box2 = Box
    class Pallet < Box2
    end
    class Bin < Shelf
    end
    LIMIT: Integer
    Crate::Lid::DEPTH: Integer
  RBS

  def claims(files, known: ->(_) { false })
    Dir.mktmpdir do |dir|
      files.each { Probe.write(dir, _1, _2) }
      Sigfactory::Declarations.read(dir, []).claims(known)
    end
  end

  def at(line, column) = Sigfactory::FalseSignatures::Place.new(path: "sig/crate.rbs", line: line, column: column)

  def test_each_class_and_module_is_claimed_where_it_is_declared
    assert_equal [["Crate", "class", at(1, 0)], ["Crate::Lid", "class", at(18, 2)], ["Stackable", "module", at(21, 0)],
                  ["Ordering", "module", at(22, 0)], ["Box", "class", at(23, 0)], ["Pallet", "class", at(25, 0)], ["Bin", "class", at(27, 0)]],
                 claims({ "sig/crate.rbs" => CRATE }).namespaces.map { [_1.name, _1.kind, _1.at] }
  end

  # An interface is no module. An alias's name is not its class's, and a
  # name that resolves to nothing declared names nothing to hold against
  # the app, so neither has a name.
  def test_a_superclass_and_a_mixin_are_claimed_by_the_name_rbs_resolves
    assert_equal [["Crate", "superclass", "Box"], ["Crate", "include", "Stackable"], ["Crate", "extend", "Ordering"],
                  ["Crate::Lid", "superclass", "Box"], ["Pallet", "superclass", nil], ["Bin", "superclass", nil]],
                 claims({ "sig/crate.rbs" => CRATE }).relations.map { [_1.owner, _1.how, _1.name] }
  end

  def test_a_name_resolves_innermost_first_and_through_what_other_signatures_declare
    rbs = "module Depot\n  class Box end\n  class Crate < Box\n  end\nend\nclass Box end\nclass Bin < Shelf\nend\n"
    assert_equal [%w[Depot::Crate superclass Depot::Box], %w[Bin superclass Shelf]],
                 claims({ "sig/depot.rbs" => rbs }, known: ->(name) { name == "Shelf" }).relations.map { [_1.owner, _1.how, _1.name] }
  end

  # A `use` changes what a written name means in its file.
  def test_a_file_with_directives_names_no_superclass_or_mixin
    claimed = claims({ "sig/depot.rbs" => "use Depot::*\nclass Crate < Box\n  include Stackable\nend\n", "sig/box.rbs" => "class Box end\nmodule Stackable end\n" })
    assert_equal [["Crate", "superclass", nil], ["Crate", "include", nil]], claimed.relations.map { [_1.owner, _1.how, _1.name] }
    assert_equal %w[Box Stackable Crate], claimed.namespaces.map(&:name)
  end

  def test_constants_are_claimed_of_the_class_or_module_that_holds_them
    assert_equal [["Crate", "SIZES", at(5, 2)], ["Object", "LIMIT", at(29, 0)], ["Crate::Lid", "DEPTH", at(30, 0)]],
                 claims({ "sig/crate.rbs" => CRATE }).constants.map { [_1.owner, _1.name, _1.at] }
  end

  # initialize is private and `def self?.x` is both, as RBS reads them; an
  # alias says nothing of its visibility; `(?)` claims no parameters.
  def test_methods_are_claimed_with_their_visibility_and_the_calls_each_overload_allows
    methods = claims({ "sig/crate.rbs" => CRATE }).methods.map { [_1.name, _1.singleton, _1.visibility, _1.shapes.map(&:text), _1.at.line] }
    assert_equal [["label", false, "public", ["()"], 6], ["weight", false, "public", ["()"], 7], ["weight=", false, "public", ["(Integer)"], 7],
                  ["initialize", false, "private", ["(String label)"], 8],
                  ["fill", false, "public", ["(Integer count, ?String note, *Integer more, size: Integer, ?color: String, **untyped)"], 9],
                  ["stack", true, "public", ["()"], 11], ["measure", true, "public", ["(Integer)"], 12], ["measure", false, "private", ["(Integer)"], 12],
                  ["tag", false, nil, [], 13], ["seal", false, "private", ["()"], 15], ["open", false, "public", ["()"], 16]], methods
  end

  def test_an_overload_says_the_calls_it_allows
    fill = claims({ "sig/crate.rbs" => CRATE }).methods.find { _1.name == "fill" }
    assert_equal [{ required: 1, optional: 1, rest: true, trailing: 0, required_keywords: ["size"], optional_keywords: ["color"], keyword_rest: true, at: at(9, 12) }],
                 fill.shapes.map { _1.to_h.except(:text) }
  end

  def test_the_request_names_each_class_or_module_and_what_is_claimed_of_it
    request = claims({ "sig/crate.rbs" => CRATE }).request
    assert_equal({ instance: %w[fill initialize label measure open seal tag weight weight=], singleton: %w[measure stack], constants: %w[SIZES], ancestors: true },
                 request["Crate"].to_h)
    assert_equal({ instance: [], singleton: [], constants: %w[LIMIT], ancestors: false }, request["Object"].to_h)
    assert_equal %w[Bin Box Crate Crate::Lid Object Ordering Pallet Stackable], request.keys
  end

  # A mixin is asked about by its owner's ancestors even where its name
  # resolves to nothing, so what other files declare never changes what
  # the app is asked.
  def test_a_mixin_asks_for_its_owners_ancestors_whatever_it_names
    request = claims({ "sig/depot.rbs" => "class Crate\n  include Unknown\nend\nclass Lid < Unknown\nend\n" }).request
    assert_equal [true, false], [request["Crate"].ancestors, request["Lid"].ancestors]
  end
end

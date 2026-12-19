# frozen_string_literal: true

# Holds the builder of the shipped file to the committed file, and, with
# made-up contracts over a made-up gem, to one good row and to each
# refusal: a method that the reviewed list does not hold or holds with no
# claim, a type that is no RBS method type or names a class not from the
# root, one method given twice, a method with no def, a method no file
# defines, a member with no locked gems to read, a contract that stands
# on no gem, and a statement that defines a method that no file or two
# files hold, a delegate statement whose by: leaves out Module#delegate or
# the generate it calls,
# a reader of a variable with a writer that by: leaves out, and a method a
# generator makes whose body no archive of the cache holds as read.

require "minitest/autorun"
require "hegel"
require "rubygems/package"
require "stringio"
require "tmpdir"
require "zlib"
require_relative "shipped"

class ShippedTest < Minitest::Test
  include Hegel::Syntax::Methods

  C = Sigfactory::Contracts
  STAMP = "lib/parcel_post/stamp.rb"
  SOURCE = "module ParcelPost\n  class Stamp\n    def code(size = 1)\n      @code\n    end\n    attr_reader :ink\n  end\nend\n"
  KEY = "parcel_post #{STAMP} ParcelPost::Stamp#code@0"
  REVIEWED = {
    "form" => { "name" => Sigfactory::TreeDigest.form_name },
    KEY => { "claim" => "code gives the stamp's code.", "reviewed" => { "bb" => "parcel_post-1.2.0", "aa" => "parcel_post-1.1.0" } }
  }.freeze
  HEAD = %(    stands_on "parcel_post", "#{STAMP}" => ["ParcelPost::Stamp#code: @code"]\n)

  # A root with one contract a path, each with its head and a write.
  def root(contracts)
    dir = Dir.mktmpdir
    Minitest.after_run { FileUtils.remove_entry(dir) }
    contracts.each do |path, head|
      name = File.basename(path)
      FileUtils.mkdir_p(File.join(dir, path))
      constant = name.split("_").map(&:capitalize).join
      File.write(File.join(dir, path, "#{name}.rb"),
                 "module Contracts\n  class #{constant} < Contract\n    about \"A made-up contract.\"\n#{head}    def self.write(page) = nil\n  end\nend\n")
    end
    dir
  end

  def gives(type = "(?::Integer size) -> ::String", method: "ParcelPost::Stamp#code", by: '["ParcelPost::Stamp#code"]')
    %(    gives "#{method}", "#{type}", by: #{by}\n)
  end

  # The made-up gem's locked files, in place of the archives of a cache,
  # with the gems in the shop's lock.
  def locked(sources = { STAMP => SOURCE })
    original = LockedFiles.method(:evidence)
    packages = Inventory.method(:packages)
    LockedFiles.define_singleton_method(:evidence) do |_lock, _cache, files:, partial: [], &block|
      files.values.flat_map(&:keys).to_h { [_1, block.(_1, sources.fetch(_1))] }
    end
    Inventory.define_singleton_method(:packages) { |_lock, _cache| [{ name: "activesupport" }, { name: "parcel_post" }] }
    yield
  ensure
    LockedFiles.define_singleton_method(:evidence, original)
    Inventory.define_singleton_method(:packages, packages)
  end

  def text(dir, reviewed: REVIEWED, cache: "/cache", members: nil) = Contracts::Shipped.text(root: dir, reviewed:, lock: "", cache:, members:)

  def refusal(dir, **options)
    locked { assert_raises(Contracts::Shipped::Refused) { text(dir, **options) }.message }
  end

# A plain checkout has no cache of the shop's locked gems, so there the
# members of the committed file stand in for the read of the locked
# source, and the rest is built. SIGFACTORY_SHOP_CACHE names a cache
# (dependencies/cache_shop.rb fills one) for the whole build.
def test_the_contract_folders_give_the_committed_file
  committed = File.read(Contracts::Shipped::FILE, encoding: "UTF-8")
  cache = ENV["SIGFACTORY_SHOP_CACHE"]
  members = C.read(committed).flat_map(&:typed).to_h { ["#{_1.owner}##{_1.name}#{" for #{_1.expands}" if _1.partial}", _1] } unless cache
  guarded = C.read(committed).select { _1.guards.any? }.to_h { [_1.name, _1] } unless cache
  assert_equal committed, Contracts::Shipped.text(cache:, members:, guarded:)
end

  # A gem the shop's lock lacks is read from its archive at each version
  # the reviewed list names, and every version must give the one text.
  def test_a_gem_the_shop_does_not_lock_is_read_from_the_reviewed_archives
    dir = root("gems/parcel_post/stamp_archives" => HEAD + gives)
    both = ->(older, newer) { archive(older, "parcel_post-1.1.0").tap { FileUtils.cp(File.join(archive(newer), "parcel_post-1.2.0.gem"), _1) } }
    member = C.read(locked { text(dir) }).flat_map(&:typed)
    assert_equal member, C.read(text(dir, cache: both.(SOURCE, SOURCE))).flat_map(&:typed)
    assert_match(/stands on parcel_post #{STAMP}, and the cache has no parcel_post-1\.1\.0/, assert_raises(Contracts::Shipped::Refused) { text(dir, cache: archive(SOURCE)) }.message)
    assert_match(/whose text differs among parcel_post-1\.1\.0, parcel_post-1\.2\.0/, assert_raises(Contracts::Shipped::Refused) { text(dir, cache: both.(SOURCE, SOURCE.sub("1)", "2)"))) }.message)
    assert_match(/parcel_post-1\.1\.0 #{STAMP} does not hold "ParcelPost::Stamp#code: @code"/, assert_raises(Contracts::Shipped::Refused) { text(dir, cache: both.(SOURCE.sub("@code", "@mark"), SOURCE)) }.message)
  end

  def test_one_gives_is_one_shipped_contract
    dir = root("gems/parcel_post/stamp_codes" => HEAD + gives)
    premise = C::Premise.new(gem: "parcel_post", path: STAMP, key: "ParcelPost::Stamp#code@0", bodies: %w[aa bb])
    member = C::Member.new(owner: "ParcelPost::Stamp", name: "code", gem: "parcel_post", path: STAMP, shape: "(?untyped size)", type: "(?::Integer size) -> ::String", defined_by: nil, statement: nil, reads: nil, reaches: nil, writers: [], generator: nil, expands: nil, by: ["ParcelPost::Stamp#code"])
    expected = C.dump([C::Contract.new(name: "parcel_post/stamp_codes: ParcelPost::Stamp#code", premises: [premise], typed: [member], guards: [], assumed: [])])
    locked { assert_equal expected, text(dir) }
    # A member that stands in keeps the contract's own type.
    stand_in = { "ParcelPost::Stamp#code" => member.with(type: "() -> ::Integer") }
    assert_equal expected, text(dir, cache: nil, members: stand_in)
    assert_match(/the committed file has no member of ParcelPost::Stamp#code/, refusal(dir, cache: nil, members: {}))
    assert_equal [C::Contract.new(name: "parcel_post/stamp_codes: ParcelPost::Stamp#code", premises: [premise], typed: [member], guards: [], assumed: [])], C.read(expected)

    # A method read through a reader gets the reader's variable and
    # writers, and one read through no reader of another row is refused.
    sealed = gives + %(    gives "ParcelPost::Stamp#seal", "() -> ::String", by: ["ParcelPost::Stamp#code"], reads: "@_seal", writers: ["code"]\n)
    through = sealed + %(    gives "ParcelPost::Stamp#mark", "() -> ::String", by: ["ParcelPost::Stamp#code"], defined_by: "delegate :mark, to: :seal", shape: "()", through: "ParcelPost::Stamp#seal"\n)
    stand_in = { "ParcelPost::Stamp#code" => member, "ParcelPost::Stamp#seal" => member.with(name: "seal", reads: "@_seal", writers: ["code"]),
                 "ParcelPost::Stamp#mark" => member.with(name: "mark") }
    marked = C.read(text(root("gems/parcel_post/stamp_marks" => HEAD + through), cache: nil, members: stand_in)).flat_map(&:typed).find { _1.name == "mark" }
    assert_equal ["@_seal", ["code"]], [marked.reaches, marked.writers]
    stray = gives + %(    gives "ParcelPost::Stamp#mark", "() -> ::String", by: ["ParcelPost::Stamp#code"], through: "ParcelPost::Stamp#code"\n)
    assert_match(/gives ParcelPost::Stamp#mark through ParcelPost::Stamp#code, which no contract gives as a reader with reads:/,
                 refusal(root("gems/parcel_post/stamp_strays" => HEAD + stray), cache: nil, members: stand_in))
  end

  # A def that keeps its value in a variable has it as the variable its
  # member reaches, so a write of the app's takes the type away; a def
  # whose file writes no such variable is refused.
  def test_a_def_that_keeps_its_value_reaches_its_variable
    kept = %(    gives "ParcelPost::Stamp#code", "(?::Integer size) -> ::String", by: ["ParcelPost::Stamp#code"], keeps: "@code"\n)
    dir = root("gems/parcel_post/stamp_kept" => HEAD + kept)
    keeping = "module ParcelPost\n  class Stamp\n    def code(size = 1)\n      @code ||= size.to_s\n    end\n  end\nend\n"
    member = locked({ STAMP => keeping }) { C.read(text(dir)).flat_map(&:typed).first }
    assert_equal ["@code", []], [member.reaches, member.writers]
    assert_match(/gives ParcelPost::Stamp#code, which keeps its value in @code, and #{STAMP} writes no @code/, refusal(dir))
  end

  def test_a_method_the_reviewed_list_does_not_hold_is_refused
    dir = root("gems/parcel_post/stamp_unread" => HEAD + gives(by: '["ParcelPost::Stamp#ink"]'))
    assert_match(/stands by ParcelPost::Stamp#ink, and the reviewed list holds no body of it in a file the contract stands on \(parcel_post #{STAMP}\)\. .*method_review\.rb accept/, refusal(dir))
    unclaimed = REVIEWED.merge(KEY => REVIEWED.fetch(KEY).merge("claim" => ""))
    dir = root("gems/parcel_post/stamp_unclaimed" => HEAD + gives)
    assert_match(/whose entry has no claim\. Write it with `ruby verification\/dependencies\/method_review\.rb claim/, refusal(dir, reviewed: unclaimed))
    other = REVIEWED.merge("form" => { "name" => "tree-0" })
    assert_match(/holds digests of the form "tree-0"/, refusal(dir, reviewed: other))
  end

  def test_a_type_that_is_no_rbs_method_type_or_names_a_class_not_from_the_root_is_refused
    dir = root("gems/parcel_post/stamp_broken" => HEAD + gives("(::Integer -> ::String"))
    assert_match(/gives ParcelPost::Stamp#code the type "\(::Integer -> ::String", which is no RBS method type/, refusal(dir))
    dir = root("gems/parcel_post/stamp_relative" => HEAD + gives("(Integer) { (::ParcelPost::Ink) -> _Wet } -> ::Array[Code]"))
    assert_match(/names Integer, Code, _Wet not from the root/, refusal(dir))
  end

  def test_one_method_given_twice_is_refused
    dir = root("gems/parcel_post/stamp_first" => HEAD + gives, "gems/parcel_post/stamp_second" => HEAD + gives)
    assert_match(/stamp_second gives ParcelPost::Stamp#code, which stamp_first gives already/, refusal(dir))
  end

  def test_a_member_must_be_a_def_in_a_file_the_contract_stands_on
    dir = root("gems/parcel_post/stamp_ink" => HEAD + gives(method: "ParcelPost::Stamp#ink"))
    assert_match(/gives ParcelPost::Stamp#ink, which #{STAMP} defines with no def/, refusal(dir))
    dir = root("gems/parcel_post/stamp_seal" => HEAD + gives(method: "ParcelPost::Stamp#seal"))
    assert_match(/gives ParcelPost::Stamp#seal, and no file it stands on in the shop's lock defines it/, refusal(dir))
    dir = root("gems/parcel_post/stamp_uncached" => HEAD + gives)
    assert_match(/cache_shop\.rb DIR/, refusal(dir, cache: nil))
  end

  def test_a_contract_that_stands_on_no_gem_gives_no_type
    dir = root("shapes/plain_stamp" => HEAD + gives)
    assert_match(/a contract under shapes\/ stands on no gem/, refusal(dir))
  end

  def test_the_word_takes_a_method_a_type_and_what_it_stands_by
    contract = Class.new(Contracts::Contract)
    assert_equal [], contract.gives
    assert_match(/name an instance method as Owner#name/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp.code", "() -> ::String", by: ["ParcelPost::Stamp#code"]) }.message)
    assert_match(/by: names the methods the type stands on, and is not empty/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#code", "() -> ::String", by: []) }.message)
    assert_match(/by: names each method as Owner#name, .*not "code"/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#code", "() -> ::String", by: ["code"]) }.message)
    assert_match(/registry: names the registry entry that builds the arguments for a class made for each model, so it goes with answered_by:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#code", "(?) -> bool", by: ["ParcelPost::Stamp#code"], registry: "update") }.message)
    assert_match(/assumes: is a list of sentences/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#code", "() -> ::String", by: ["ParcelPost::Stamp#code"], assumes: [""]) }.message)
    contract.gives("ParcelPost::Stamp#code", "() -> ::String", by: "ParcelPost::Stamp#code")
    assert_equal [{ method: "ParcelPost::Stamp#code", type: "() -> ::String", by: ["ParcelPost::Stamp#code"], defined_by: nil, shape: nil, reads: nil, writers: [], through: nil, keeps: nil, generator: nil, expands: nil, answered_by: nil, registry: nil, partial: false, assumes: [], calls: [] }], contract.gives
    # A method of def self.name is named with a dot, as the reviewed list keys it.
    contract.gives("ParcelPost::Stamp#ink", "() -> ::String", by: ["ParcelPost.ink", "ParcelPost::<<self#press"])
    assert_equal ["ParcelPost.ink", "ParcelPost::<<self#press"], contract.gives.last.fetch(:by)
    assert_match(/reads: names an instance variable/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#seal", "() -> ::String", by: "ParcelPost::Stamp#code", reads: "seal") }.message)
    assert_match(/writers: names the public methods in by: that write the variable, so it goes with reads:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#seal", "() -> ::String", by: "ParcelPost::Stamp#code", writers: ["code"]) }.message)
    assert_match(/writers: names methods of by:, or the accessor's own writer, by their names, not "press"/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#seal", "() -> ::String", by: "ParcelPost::Stamp#code", reads: "@_seal", writers: ["press"]) }.message)
    assert_match(/through: goes without reads:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#seal", "() -> ::String", by: "ParcelPost::Stamp#code", reads: "@_seal", through: "ParcelPost::Stamp#ink") }.message)
    assert_match(/through: names the reader/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#seal", "() -> ::String", by: "ParcelPost::Stamp#code", through: "ink") }.message)
    assert_match(/reads: goes without defined_by: and shape:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#seal", "() -> ::String", by: "ParcelPost::Stamp#code", reads: "@_seal", defined_by: "attr_internal :seal", shape: "()") }.message)
    assert_match(/keeps: names an instance variable/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#code", "() -> ::String", by: "ParcelPost::Stamp#code", keeps: "code") }.message)
    assert_match(/keeps: names the variable of a def, so it goes without reads:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#seal", "() -> ::String", by: "ParcelPost::Stamp#code", reads: "@_seal", keeps: "@_seal") }.message)
    assert_match(/defined_by: and shape: go together/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#tag", "() -> ::String", by: "ParcelPost::Stamp#code", defined_by: "delegate :tag, to: :label") }.message)
    assert_match(/generator: goes with expands:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#mark_%{scope}", "() -> ::String", by: "ParcelPost::Stamp.define_marks", generator: "ParcelPost::Stamp.define_marks", defined_by: "def x", shape: "()") }.message)
    assert_match(/generator: names a method of by:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#mark_%{scope}", "() -> ::String", by: "ParcelPost::Stamp#code", generator: "ParcelPost::Stamp.define_marks", expands: "devise_mappings", defined_by: "def x", shape: "()") }.message)
    assert_match(/hold %\{...\} exactly when generator:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#mark_%{scope}", "() -> ::String", by: "ParcelPost::Stamp#code") }.message)
    assert_match(/keeps: names an instance variable/, assert_raises(ArgumentError) { contract.gives("ParcelPost::Stamp#code", "() -> ::String", by: "ParcelPost::Stamp#code", keeps: "@code_%{scope}") }.message)
    # A plain def whose type names a class the app decides: only the type
    # holds %{...}, with expands: and no generator.
    contract.gives("ParcelPost::<<self#stamp", "() -> ::%{application}", by: "ParcelPost::<<self#stamp", keeps: "@stamp", writers: ["stamp="], expands: "rails_application")
    assert_equal({ method: "ParcelPost::<<self#stamp", type: "() -> ::%{application}", by: ["ParcelPost::<<self#stamp"], defined_by: nil, shape: nil, reads: nil, writers: ["stamp="],
                   through: nil, keeps: "@stamp", generator: nil, expands: "rails_application", answered_by: nil, registry: nil, partial: false, assumes: [], calls: [] }, contract.gives.last)
    assert_match(/the type holds %\{...\} exactly when expands:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::<<self#stamp", "() -> ::%{application}", by: "ParcelPost::<<self#stamp") }.message)
    assert_match(/the type holds %\{...\} exactly when expands:/, assert_raises(ArgumentError) { contract.gives("ParcelPost::<<self#stamp", "() -> ::String", by: "ParcelPost::<<self#stamp", expands: "rails_application") }.message)
    assert_match(/not "ink="/, assert_raises(ArgumentError) { contract.gives("ParcelPost::<<self#stamp", "() -> ::String", by: "ParcelPost::<<self#stamp", keeps: "@stamp", writers: ["ink="]) }.message)
    assert_match(/or a method of the object as Owner::<<self#name/, assert_raises(ArgumentError) { contract.gives("ParcelPost.stamp", "() -> ::String", by: "ParcelPost::<<self#stamp") }.message)
  end

  LINES = "module ParcelPost\n  class Stamp\n    delegate :tag, to: :label\n    attr_internal :seal\n    def code(size = 1) = @code\n  end\nend\n"
  TWICE = "module ParcelPost\n  class Sheet\n    delegate :tag, to: :label\n  end\nend\n"
  SHEET = "lib/parcel_post/sheet.rb"

  def by_line(method, text, by: ["ParcelPost::Stamp#code"]) = %(    gives "#{method}", "() -> ::String", by: #{by.inspect}, defined_by: #{text.inspect}, shape: "()"\n)

  DELEGATION = "lib/active_support/core_ext/module/delegation.rb"
  GENERATION = "lib/active_support/delegation.rb"
  GENERATE = "ActiveSupport::Delegation::<<self#generate"
  DELEGATING = %(    stands_on "parcel_post", "#{STAMP}" => ["ParcelPost::Stamp#code: @code"]\n) +
               %(    stands_on "activesupport", "#{DELEGATION}" => ["Module#delegate: Delegation.generate(self, methods, to: to)"], "#{GENERATION}" => ["#{GENERATE}: owner.module_eval(methods.join)"]\n)
  DELEGATED = REVIEWED.merge(
    "activesupport #{DELEGATION} Module#delegate@0" => { "claim" => "delegate hands the statement to generate.", "reviewed" => { "cc" => "activesupport-8.1.4.1" } },
    "activesupport #{GENERATION} #{GENERATE}@0" => { "claim" => "generate defines a method that calls the target.", "reviewed" => { "dd" => "activesupport-8.1.4.1" } }
  ).freeze
  DELEGATE_SOURCE = "class Module\n  def delegate(*methods, to: nil)\n    Delegation.generate(self, methods, to: to)\n  end\nend\n"
  GENERATE_SOURCE = "module Delegation\n  class << self\n    def generate(owner, methods, to: nil)\n      owner.module_eval(methods.join)\n    end\n  end\nend\n"

  # A method that a call in a class body defines is held to the digest of
  # that statement, found once in the files the contract stands on.
  def test_a_method_a_statement_defines_is_held_to_that_statement
    dir = root("gems/parcel_post/stamp_tags" => DELEGATING + by_line("ParcelPost::Stamp#tag", "delegate :tag, to: :label", by: ["ParcelPost::Stamp#code", "Module#delegate", GENERATE]))
    shipped = locked({ STAMP => LINES, DELEGATION => DELEGATE_SOURCE, GENERATION => GENERATE_SOURCE }) { text(dir, reviewed: DELEGATED) }
    member = C.read(shipped).first.typed.first
    node = Prism.parse(LINES).value.statements.body.first.body.body.first.body.body.first
    assert_equal [STAMP, "()", "delegate :tag, to: :label", Sigfactory::TreeDigest.of(node, Encoding::UTF_8)], [member.path, member.shape, member.statement, member.defined_by]

    # What a delegate statement does is the body of Module#delegate.
    dir = root("gems/parcel_post/stamp_bare" => HEAD + by_line("ParcelPost::Stamp#tag", "delegate :tag, to: :label"))
    assert_match(/which a delegate statement defines: .*put Module#delegate and #{Regexp.escape(GENERATE)} in by:/, locked({ STAMP => LINES }) { assert_raises(Contracts::Shipped::Refused) { text(dir) }.message })
    dir = root("gems/parcel_post/stamp_half" => DELEGATING + by_line("ParcelPost::Stamp#tag", "delegate :tag, to: :label", by: ["ParcelPost::Stamp#code", "Module#delegate"]))
    message = locked({ STAMP => LINES, DELEGATION => DELEGATE_SOURCE, GENERATION => GENERATE_SOURCE }) { assert_raises(Contracts::Shipped::Refused) { text(dir, reviewed: DELEGATED) }.message }
    assert_match(/put #{Regexp.escape(GENERATE)} in by:, .*stand on activesupport #{GENERATION}\z/, message)

    dir = root("gems/parcel_post/stamp_none" => HEAD + by_line("ParcelPost::Stamp#tag", "delegate :tag, to: :ink"))
    assert_match(/defined by "delegate :tag, to: :ink", which no file it stands on in the shop's lock holds as a statement/, locked({ STAMP => LINES }) { assert_raises(Contracts::Shipped::Refused) { text(dir) }.message })
    two = %(    stands_on "parcel_post", "#{STAMP}" => ["ParcelPost::Stamp#code: @code"], "#{SHEET}" => []\n)
    dir = root("gems/parcel_post/stamp_two" => two + by_line("ParcelPost::Stamp#tag", "delegate :tag, to: :label"))
    message = locked({ STAMP => LINES, SHEET => TWICE }) { assert_raises(Contracts::Shipped::Refused) { text(dir) }.message }
    assert_match(/which parcel_post\/#{STAMP}:3 and parcel_post\/#{SHEET}:3 hold: stand on one/, message)
    dir = root("gems/parcel_post/stamp_seals" => HEAD + by_line("ParcelPost::Stamp#seal", "attr_internal :seal"))
    assert_match(/a reader that attr_internal makes: .*name the variable with reads:/, locked({ STAMP => LINES }) { assert_raises(Contracts::Shipped::Refused) { text(dir) }.message })
  end
  SEALS = "module ParcelPost\n  class Stamp\n    attr_internal_reader :seal\n    def code(size = 1) = @code\n    def press(seal) = @_seal = seal\n  end\nend\n"
  PRESS = "parcel_post #{STAMP} ParcelPost::Stamp#press@0"

  def by_reader(by, writers: ["press"]) = %(    gives "ParcelPost::Stamp#seal", "() -> ::String", by: #{by.inspect}, reads: "@_seal", writers: #{writers.inspect}\n    at_run_time "the stamp", assumed: "a stamp is pressed before it is read"\n)

  # The gem's files the scan of writers reads, in place of the archives of
  # a cache.
  def sealed(dir, **options)
    sources = { STAMP => SEALS }
    locked(sources) { assert_raises(Contracts::Shipped::Refused) { text(dir, **options) }.message }
  end

  def mentioning(files)
    original = Contracts::Shipped.method(:mentioning)
    Contracts::Shipped.define_singleton_method(:mentioning) { |_lock, _cache, _name, variable| files.select { _2.include?(variable) } }
    yield
  ensure
    Contracts::Shipped.define_singleton_method(:mentioning, original)
  end

  def test_only_a_write_on_a_separate_object_can_be_left_out
    dir = root("gems/parcel_post/stamp_owners" => HEAD + by_reader(["ParcelPost::Stamp#code", "ParcelPost::Stamp#press"]))
    reviewed = REVIEWED.merge(PRESS => { "claim" => "press sets the seal.", "reviewed" => { "cc" => "parcel_post-1.2.0" } })
    files = { STAMP => SEALS, "other.rb" => <<~RUBY }
      module ParcelPost
        class Label
          def show = @_seal = :red
        end
        class Label::Note < Label
          def note = self.instance_variable_set(:@_seal, :blue)
        end
      end
    RUBY
    shipped = mentioning(files) { locked(files) { text(dir, reviewed:) } }
    assert_equal ["press"], C.read(shipped).first.typed.first.writers

    # An opening alone gives no parent. It must not hide the declaration
    # in a file without a single mention of the seal.
    files["parent.rb"] = "module ParcelPost\n  class Label < Stamp\n  end\nend\n"
    error = mentioning(files) { sealed(dir, reviewed:) }
    assert_includes error, "ParcelPost::Label#show"
    assert_includes error, "ParcelPost::Label::Note#note"

    files["parent.rb"] = "module ParcelPost\n  class Label < factory()\n  end\nend\n"
    assert_includes mentioning(files) { sealed(dir, reviewed:) }, "ParcelPost::Label#show"

    files.delete("parent.rb")
    files["mixin.rb"] = <<~RUBY
      module Sealer
        def mark = @_seal = :red
      end
      module Labels
        include Sealer
      end
      class ParcelPost::Label
        prepend Labels
      end
    RUBY
    shipped = mentioning(files) { locked(files) { text(dir, reviewed:) } }
    assert_equal ["press"], C.read(shipped).first.typed.first.writers
    files["mixin.rb"] += "class ParcelPost::Stamp\n  include Labels\nend\n"
    assert_includes mentioning(files) { sealed(dir, reviewed:) }, "Sealer#mark"
  end

  # Ruby's own reader of a variable is named by its variable, and every
  # def of the gem that writes the variable stands in by:, so the type is
  # what those write; what the contract assumes ships with it.
  def test_a_reader_ships_with_its_variable_and_every_writer_stands_by_it
    reviewed = REVIEWED.merge(PRESS => { "claim" => "press writes the seal it is given.", "reviewed" => { "cc" => "parcel_post-1.2.0" } })
    head = HEAD + by_reader(["ParcelPost::Stamp#code", "ParcelPost::Stamp#press"]) + %(    assumes "no app presses a stamp twice"\n)
    dir = root("gems/parcel_post/stamp_sealed" => head)
    shipped = mentioning({ STAMP => SEALS }) { locked({ STAMP => SEALS }) { text(dir, reviewed:) } }
    contract = C.read(shipped).first
    assert_equal [STAMP, "()", "@_seal", nil], contract.typed.first.then { [_1.path, _1.shape, _1.reads, _1.defined_by] }
    # What it reads at run time comes first, then what it assumes of the app.
    assert_equal ["a stamp is pressed before it is read", "no app presses a stamp twice"], contract.assumed
    # A type derived on a condition of its own ships it with that type alone.
    own = root("gems/parcel_post/stamp_waxed" => head.sub(%(writers: ["press"]\n), %(writers: ["press"], assumes: "no app waxes a stamp"\n)))
    waxed_contract = C.read(mentioning({ STAMP => SEALS }) { locked({ STAMP => SEALS }) { text(own, reviewed:) } }).first
    assert_equal ["a stamp is pressed before it is read", "no app presses a stamp twice", "no app waxes a stamp"], waxed_contract.assumed
    # Another class of the file may name a reader of the same name.
    waxed = SEALS.sub("end\nend\n", "end\n  class Wax\n    attr_reader :seal\n  end\nend\n")
    shipped = mentioning({ STAMP => waxed }) { locked({ STAMP => waxed }) { text(dir, reviewed:) } }
    assert_equal "@_seal", C.read(shipped).first.typed.first.reads

    assert_equal ["press"], contract.typed.first.writers
    # A public writer takes any value from its caller, so writers: names it.
    message = mentioning({ STAMP => SEALS }) { sealed(root("gems/parcel_post/stamp_open" => HEAD + by_reader(["ParcelPost::Stamp#code", "ParcelPost::Stamp#press"], writers: [])), reviewed:) }
    assert_match(/whose public writers are press, and writers: names none: name each public writer in writers:/, message)
    hidden = SEALS.sub("    def press", "    private\n    def press")
    shipped = mentioning({ STAMP => hidden }) { locked({ STAMP => hidden }) { text(root("gems/parcel_post/stamp_hidden" => HEAD + by_reader(["ParcelPost::Stamp#code", "ParcelPost::Stamp#press"], writers: [])), reviewed:) } }
    assert_equal [], C.read(shipped).first.typed.first.writers
    message = mentioning({ STAMP => hidden }) { locked({ STAMP => hidden }) { assert_raises(Contracts::Shipped::Refused) { text(dir, reviewed:) }.message } }
    assert_match(/whose public writers are none, and writers: names press/, message)
    # An accessor makes a public writer, and a def that calls a writer on
    # self passes its value on, so each is a writer too.
    relayed = SEALS.sub("attr_internal_reader :seal", "attr_internal :seal").sub("  end\nend\n", "    def relay(seal) = press(seal)\n  end\nend\n")
    message = mentioning({ STAMP => relayed }) { locked({ STAMP => relayed }) { assert_raises(Contracts::Shipped::Refused) { text(dir, reviewed:) }.message } }
    assert_match(/which ParcelPost::Stamp#relay also writes: put each in by:/, message)
    relay = REVIEWED.merge(reviewed).merge("parcel_post #{STAMP} ParcelPost::Stamp#relay@0" => { "claim" => "relay passes the seal on to press.", "reviewed" => { "dd" => "parcel_post-1.2.0" } })
    message = mentioning({ STAMP => relayed }) { locked({ STAMP => relayed }) { assert_raises(Contracts::Shipped::Refused) { text(root("gems/parcel_post/stamp_relayed" => HEAD + by_reader(["ParcelPost::Stamp#code", "ParcelPost::Stamp#press", "ParcelPost::Stamp#relay"])), reviewed: relay) }.message } }
    assert_match(/whose public writers are press, relay, seal=, and writers: names press/, message)

    dir = root("gems/parcel_post/stamp_unpressed" => HEAD + by_reader(["ParcelPost::Stamp#code"], writers: []))
    message = mentioning({ STAMP => SEALS }) { sealed(dir, reviewed:) }
    assert_match(/as a reader of @_seal, which ParcelPost::Stamp#press also writes: put each in by:/, message)
    other = { "lib/parcel_post/press.rb" => "module ParcelPost\n  class Press\n    def stamp(it) = it.instance_variable_set(:@_seal, :wax)\n  end\nend\n" }
    message = mentioning({ STAMP => SEALS }.merge(other)) { sealed(root("gems/parcel_post/stamp_waxed" => HEAD + by_reader(["ParcelPost::Stamp#code", "ParcelPost::Stamp#press"])), reviewed:) }
    assert_match(/which ParcelPost::Press#stamp also writes/, message)
    loose = { STAMP => SEALS, "lib/parcel_post/boot.rb" => "ParcelPost::Stamp.new.instance_variable_set(\"@_seal\", :wax)\n" }
    message = mentioning(loose) { sealed(root("gems/parcel_post/stamp_loose" => HEAD + by_reader(["ParcelPost::Stamp#code", "ParcelPost::Stamp#press"])), reviewed:) }
    assert_match(%r{parcel_post lib/parcel_post/boot\.rb:1 writes @_seal outside a def}, message)
    message = mentioning({ STAMP => SEALS }) { sealed(root("gems/parcel_post/stamp_inks" => HEAD + by_reader(["ParcelPost::Stamp#code"], writers: []).sub("#seal", "#ink")), reviewed:) }
    assert_match(/no file it stands on in the shop's lock names ink in a call of attr_reader/, message)
  end

  # A method that one def of the gem makes for each value of the app. The
  # gem need not be in the shop's lock: the generator's body is read from
  # the gem's archive at each version the reviewed list names, and must
  # have the digest someone read.
  MARKS = "module ParcelPost\n  class Stamp\n    def self.define_marks(name)\n      class_eval <<~RUBY, __FILE__, __LINE__ + 1\n        def mark_\#{name}\n          @mark_\#{name} ||= Mark.new\n        end\n      RUBY\n    end\n  end\nend\n"
  DEFINE = "ParcelPost::Stamp.define_marks"
  MARKED = %(    stands_on "parcel_post", "#{STAMP}" => ["#{DEFINE}: def mark_\#{name}"]\n)

  def by_generator(type = "() -> ::%{model}?", line: 'def mark_#{name}', expands: "devise_mappings", keeps: "@mark_%{scope}")
    %(    gives "ParcelPost::Stamp#mark_%{scope}", #{type.inspect}, by: ["#{DEFINE}"], generator: "#{DEFINE}", expands: #{expands.inspect}, ) +
      %(defined_by: #{line.inspect}, shape: "()", keeps: #{keeps.inspect}\n)
  end

  # A cache with the made-up gem's archive at one version, holding source.
  def archive(source, id = "parcel_post-1.2.0", path: STAMP)
    cache = Dir.mktmpdir
    Minitest.after_run { FileUtils.remove_entry(cache) }
    gz = StringIO.new(+"")
    Zlib::GzipWriter.wrap(gz) do |writer|
      Gem::Package::TarWriter.new(writer) { _1.add_file_simple(path, 0o644, source.bytesize) { |io| io.write(source) } }
    end
    File.open(File.join(cache, "#{id}.gem"), "wb") do |file|
      Gem::Package::TarWriter.new(file) { _1.add_file_simple("data.tar.gz", 0o644, gz.string.bytesize) { |io| io.write(gz.string) } }
    end
    cache
  end

  def marks_reviewed(digest) = { "form" => REVIEWED.fetch("form"), "parcel_post #{STAMP} #{DEFINE}@0" => { "claim" => "define_marks makes mark_<name>.", "reviewed" => { digest => "parcel_post-1.2.0" } } }

  def test_a_method_a_generator_makes_ships_with_the_generator_read_from_its_archive
    digest = Sigfactory::Bodies.of(MARKS).find { _1.key == "#{DEFINE}@0" }.digest
    dir = root("gems/parcel_post/stamp_made" => MARKED + by_generator)
    contract = C.read(text(dir, reviewed: marks_reviewed(digest), cache: archive(MARKS))).first
    member = contract.typed.first
    assert_equal ["ParcelPost::Stamp", "mark_%{scope}", "parcel_post", STAMP, "()", "() -> ::%{model}?", 'def mark_#{name}', "#{DEFINE}@0", "devise_mappings", "@mark_%{scope}", nil],
                 [member.owner, member.name, member.gem, member.path, member.shape, member.type, member.statement, member.generator, member.expands, member.reaches, member.defined_by]
    assert_equal [["parcel_post", STAMP, "#{DEFINE}@0", [digest]]], contract.premises.map { [_1.gem, _1.path, _1.key, _1.bodies] }

    no_archive = assert_raises(Contracts::Shipped::Refused) { text(dir, reviewed: marks_reviewed(digest), cache: Dir.mktmpdir) }.message
    assert_match(/no archive in the cache holds a body of it that someone read \(parcel_post-1\.2\.0\): run `ruby verification\/dependencies\/reviewed_archives\.rb DIR`/, no_archive)
    unread = assert_raises(Contracts::Shipped::Refused) { text(dir, reviewed: marks_reviewed("0" * 64), cache: archive(MARKS)) }.message
    assert_match(/no archive in the cache holds a body of it that someone read/, unread)
    assert_match(/run `ruby verification\/contracts\/shipped\.rb --cache DIR` after/, assert_raises(Contracts::Shipped::Refused) { text(dir, reviewed: marks_reviewed(digest), cache: nil) }.message)

    missing = root("gems/parcel_post/stamp_made_lines" => MARKED + by_generator(line: 'def seal_#{name}'))
    assert_match(/made by the line .*def seal_.*, which parcel_post-1\.2\.0 #{STAMP} holds 0 times/, assert_raises(Contracts::Shipped::Refused) { text(missing, reviewed: marks_reviewed(digest), cache: archive(MARKS)) }.message)
    unkept = root("gems/parcel_post/stamp_made_kept" => MARKED + by_generator(keeps: "@seal_%{scope}"))
    assert_match(/keeps its value in @seal_%{scope}, and #{DEFINE} in parcel_post-1\.2\.0 #{STAMP} writes no such variable/, assert_raises(Contracts::Shipped::Refused) { text(unkept, reviewed: marks_reviewed(digest), cache: archive(MARKS)) }.message)
    elsewhere = root("gems/parcel_post/stamp_made_where" => MARKED + by_generator(expands: "stamp_inks"))
    assert_match(/for the values of stamp_inks, which the app is not asked for/, assert_raises(Contracts::Shipped::Refused) { text(elsewhere, reviewed: marks_reviewed(digest), cache: archive(MARKS)) }.message)
    colored = root("gems/parcel_post/stamp_made_colors" => MARKED + by_generator("() -> ::%{color}"))
    assert_match(/a name or type that holds %\{color\}, which no value of devise_mappings fills/, assert_raises(Contracts::Shipped::Refused) { text(colored, reviewed: marks_reviewed(digest), cache: archive(MARKS)) }.message)
  end
  # A guard: a callback, a reader, and a test that one def of the gem
  # makes for each value of the app, each found once in the generator's
  # body that someone read, and shipped as one contract with no member.
  GUARDED = "module ParcelPost\n  class Stamp\n    def self.define_marks(name)\n      class_eval <<~RUBY, __FILE__, __LINE__ + 1\n        def admit_\#{name}!(opts = {})\n          throw(:stop) unless marked_\#{name}?\n        end\n\n        def marked_\#{name}?\n          !!mark_\#{name}\n        end\n\n        def mark_\#{name}\n          @mark_\#{name} ||= Mark.new\n        end\n      RUBY\n    end\n  end\nend\n"

  def by_guard(test: 'def marked_#{name}?', values: [])
    %(    guards "ParcelPost::Stamp#admit_%{scope}!", reader: "mark_%{scope}", test: "marked_%{scope}?", type: "() -> ::%{model}", shape: "(?untyped opts)", ) +
      %(keeps: "@mark_%{scope}", clears: ["unmark"], calls: [], by: ["#{DEFINE}"], values: #{values.inspect}, generator: "#{DEFINE}", expands: "devise_mappings", ) +
      %(defined_by: { callback: 'def admit_\#{name}!(opts = {})', reader: 'def mark_\#{name}', test: #{test.inspect} }\n)
  end

  def test_a_guard_ships_as_a_contract_of_its_own
    digest = Sigfactory::Bodies.of(GUARDED).find { _1.key == "#{DEFINE}@0" }.digest
    dir = root("gems/parcel_post/stamp_guard" => MARKED + by_guard)
    contract = C.read(text(dir, reviewed: marks_reviewed(digest), cache: archive(GUARDED))).first
    assert_equal "parcel_post/stamp_guard: guard ParcelPost::Stamp#admit_%{scope}!", contract.name
    assert_empty contract.typed
    assert_equal [C::Guard.new(owner: "ParcelPost::Stamp", gem: "parcel_post", path: STAMP, callback: "admit_%{scope}!", callback_shape: "(?untyped opts)",
                               reader: "mark_%{scope}", test: "marked_%{scope}?", type: "() -> ::%{model}", clears: ["unmark"], calls: [], kept: "@mark_%{scope}",
                               generator: "#{DEFINE}@0", expands: "devise_mappings")], contract.guards

    missing = root("gems/parcel_post/stamp_guard_missing" => MARKED + by_guard(test: 'def sealed_#{name}?'))
    assert_match(/whose test the line .*def sealed_.*, which parcel_post-1\.2\.0 #{STAMP} holds 0 times/, assert_raises(Contracts::Shipped::Refused) { text(missing, reviewed: marks_reviewed(digest), cache: archive(GUARDED)) }.message)
    valued = root("gems/parcel_post/stamp_guard_value" => MARKED + by_guard(values: ["the stamp's ink"]))
    assert_match(/stands on the value "the stamp's ink", which the gem does not read/, assert_raises(Contracts::Shipped::Refused) { text(valued, reviewed: marks_reviewed(digest), cache: archive(GUARDED)) }.message)
  end

  # A value no def holds, as the terminator of a controller's callbacks:
  # the premise holds the digest of the lambda on the named line, in each
  # version of the gem the reviewed list names for a def of that file.
  def test_a_value_premise_holds_the_digest_of_the_lambda_on_its_line
    held = Contracts::Shipped::VALUES.fetch("ActionController process_action terminator")
    source = "module AbstractController\n  module Callbacks\n    included do\n      define_callbacks :process_action,\n                       #{held[:line]}\n" \
             "                       skip_after_callbacks_if_terminated: true\n    end\n  end\nend\n"
    reviewed = { "actionpack #{held[:path]} AbstractController::Callbacks#process_action@0" => { "reviewed" => { "aa" => "actionpack-8.1.4.1" } } }
    folder = Struct.new(:name).new("devise")
    premise = Contracts::Shipped.value(folder, "ActionController process_action terminator", reviewed, archive(source, "actionpack-8.1.4.1", path: held[:path]))
    assert_equal ["actionpack", held[:path], "ActionController process_action terminator", [Sigfactory::Bodies.lambda_at(source, 5)]],
                 [premise.gem, premise.path, premise.key, premise.bodies]
    refute_nil premise.bodies.first

    twice = source.sub("    end\n", "    end\n    #{held[:line]}\n")
    message = assert_raises(Contracts::Shipped::Refused) { Contracts::Shipped.value(folder, "ActionController process_action terminator", reviewed, archive(twice, "actionpack-8.1.4.1", path: held[:path])) }.message
    assert_match(/holds 2 times: it must hold it once/, message)
  end

end

# frozen_string_literal: true
require "test_helper"

class CollectionFlowTest < Minitest::Test
  def test_elements_and_data
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
      File.write(File.join(root, "lib/sample.rb"), <<~'APP')
        class Same
          def add(x)
            scopes.itself << x
          end
          def last = scopes.last
          private
          def scopes
            @scopes ||= [nil]
          end
        end
        class Chain
          def add(x)
            copy = scopes.then { |s| s }
            copy << x
          end
          def last = scopes.last
          private
          def scopes
            @scopes ||= [nil]
          end
        end
        class Hidden
          def add(x)
            scopes.tap { |a| a << x }
          end
          def last = scopes.last
          private
          def scopes
            @scopes ||= [nil]
          end
        end
        class Sample
          def escape(target)
            target.consume(stack)
          end
          def latest = stack.last
          def stack
            @stack ||= [nil]
          end
          def enter(value)
            scopes.push(value)
            scopes << :frame
          end

          def enter_alias(value)
            items = scopes
            items << value
            "done"
          end

          def current_scope
            scope = scopes.last
            [nil, :frame].include?(scope) ? "document" : scope
          end

          def save(request)
            data = { count: 1, discriminator: request.id }
            annotate(request, data)
          end

          def extract_string(range, scanner)
            result = nil
            begin
              encoding = scanner.string.encoding
              scanner.string.force_encoding("ASCII-8BIT")
              result = scanner.string[range].force_encoding(encoding)
            ensure
              scanner.string.force_encoding(encoding)
            end
            result
          end

          def fixed
            [1, 2]
          end

          private

          def scopes
            @scopes ||= [nil]
          end

          def annotate(request, data)
            request.env[:data] = data
          end
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      path = File.join(root, "sig/sigfactory/sample.rbs")
      text = File.read(path)
      %w[same chain].each do |name|
        generated = File.read(File.join(root, "sig/sigfactory/#{name}.rbs"))
        assert_match(/def last: .* -> untyped$/, generated)
        refute_includes generated, "@scopes:"
      end
      hidden = File.read(File.join(root, "sig/sigfactory/hidden.rbs"))
      assert_match(/def last: .* -> untyped$/, hidden)
      assert_match(/def add: .* -> untyped$/, hidden)
      refute_includes hidden, "@scopes:"
      refute_includes text, "@stack:"
      assert_match(/def latest: .* -> untyped$/, text)
      assert_match(/def enter_alias: .* -> ::String$/, text)
      assert_match(/def extract_string: .* -> untyped$/, text)
      refute_includes text, "@scopes:"
      assert_match(/def fixed: .* -> ::Array\[::Integer\]$/, text)
      assert_match(/def scopes: .* -> untyped$/, text)
      assert_match(/def current_scope: .* -> untyped$/, text)
      assert_match(/def annotate: \(untyped request, untyped data\)/, text)
    end
  end

  def test_arguments_across_methods
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
      File.write(File.join(root, "lib/sample.rb"), <<~'APP')
        class Sample
          def current_scope
            scope = scopes.last
            [nil, :frame].include?(scope) ? "document" : scope
          end

          def add_item(value)
            mutate(scopes, value)
          end

          def fresh(value)
            append(list: [nil], item: value)
          end

          def record(request)
            data = { count: 1, discriminator: request.id }
            keyword(data: data)
          end

          def known
            count = 2
            data = { count: count, other: 1 }
            show(data)
          end

          def changed
            count = 2
            data = { count: count, other: 1 }
            data[:other] = external
            after_write(data)
          end

          def unknown
            count = 2
            count = external
            data = { count: count, other: 1 }
            other(data)
          end

          private

          def append(list:, item:)
            list << item
          end

          def after_write(data)
            data
          end

          def other(data)
            data
          end

          def show(data)
            data
          end

          def keyword(data:)
            data
          end

          def mutate(list, item)
            list.push(item)
          end

          def scopes
            @scopes ||= [nil]
          end
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      path = File.join(root, "sig/sigfactory/sample.rbs")
      text = File.read(path)
      refute_includes text, "@scopes:"
      assert_match(/def fresh: .* -> untyped$/, text)
      assert_match(/def append: \(list: untyped, item: untyped\)/, text)
      assert_match(/def mutate: \(untyped list, untyped item\)/, text)
      assert_match(/def current_scope: .* -> untyped$/, text)
      assert_match(/def keyword: \(data: untyped\)/, text)
      assert_match(/def record: .* -> untyped$/, text)
      assert_match(/def after_write: \(untyped data\)/, text)
      assert_match(/def other: \(untyped data\)/, text)
      assert_match(/def known: .* -> ::Hash\[::Symbol, ::Integer\]$/, text)
      assert_match(/def show: \(::Hash\[::Symbol, ::Integer\] data\)/, text)
    end
  end
  def test_flattened_and_sent_mutations
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
      File.write(File.join(root, "lib/sample.rb"), <<~'APP')
        class Sample
          def flat
            a = [[1]]
            a.flatten!
            a
          end

          def sent
            a = [1]
            a.send(:<<, "s")
            a
          end

          def named(name)
            a = [1]
            a.public_send(name, "s")
            a
          end

          def read
            a = [1]
            a.send(:first)
            a
          end
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      text = File.read(File.join(root, "sig/sigfactory/sample.rbs"))
      assert_match(/def flat: .* -> untyped$/, text)
      assert_match(/def sent: .* -> untyped$/, text)
      assert_match(/def named: .* -> untyped$/, text)
      # named sends a name the text does not give to a literal, which may be
      # instance_eval of a string that defines any method, so read keeps no
      # result that a library signature gives.
      assert_match(/def read: .* -> untyped$/, text)
    end
  end
  def test_a_hash_literal_changed_through_another_name
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
      File.write(File.join(root, "lib/sample.rb"), <<~'APP')
        class Sample
          def kept
            h = { "a" => 1 }
            h["a"]
          end

          def copied(x)
            h = { "a" => 1 }
            g = h
            g["b"] = x
            h["b"]
          end

          def passed
            h = { "a" => 1 }
            put(h)
            h["b"]
          end

          def held(x)
            h = { "a" => 1 }
            [h].each { |y| y["b"] = x }
            h["b"]
          end

          def nested(x)
            h = { "a" => [1] }
            h.each_value { |v| v << x }
            h["a"]
          end

          def yielded
            h = { "a" => 1 }
            yield h
            h["b"]
          end

          def framed
            h = { "a" => 1 }
            binding.local_variable_get(:h)["b"] = "s"
            h["b"]
          end

          def put(h) = h["b"] = "s"
        end
        class Kept
          def initialize = @h = { "a" => 1 }
          def add(x) = @h["b"] = x
          def get = @h["b"]
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      text = Dir[File.join(root, "sig/sigfactory/*.rbs")].sort.map { File.read(_1) }.join
      assert_match(/def kept: .* -> \(::Integer \| nil\)$/, text)
      %w[copied passed held nested yielded framed get].each { assert_match(/def #{_1}: .* -> untyped$/, text) }
    end
  end
  def test_a_collection_handed_out_or_reached_by_reflection
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
      File.write(File.join(root, "lib/sample.rb"), <<~'APP')
        class Stored
          def get
            h = { "a" => 1 }
            m = h.method(:store)
            m.call("b", "s")
            h["b"]
          end
        end
        class Defaulted
          def get
            h = { "a" => 1 }
            h.default_proc = proc { |hh, k| hh[k] = "s" }
            h["b"]
          end
        end
        class Handed
          def initialize = @h = { "a" => 1 }
          def table = @h
          def get = @h["b"]
        end
        class Read
          attr_reader :h
          def initialize = @h = { "a" => 1 }
          def get = @h["b"]
        end
        class Base
          def add(x) = @a << x
        end
        class Sub < Base
          def initialize = @a = [1]
          def get = @a.last
        end
        module Adder
          def put(x) = @m << x
        end
        class Mixed
          include Adder
          def initialize = @m = [1]
          def get = @m.last
        end
        class Reflected
          def initialize = @h = { "a" => 1 }
          def get = @h["b"]
        end
        class Kept
          def initialize = @h = { "a" => 1 }
          def get = @h["b"]
          def size = @h.size
          private
          def table = @h
        end
      APP
      File.write(File.join(root, "lib/poke.rb"), "class Poke\n  def run(q) = q.instance_variable_get(:@g)\nend\n")
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
      type = ->(owner) { methods.find { _1["owner"] == owner && _1["name"] == "get" }.fetch("type") }
      %w[::Stored ::Defaulted ::Handed ::Read ::Sub ::Mixed].each { assert_nil type.(_1), _1 }
      # A hash is kept only where no text reads a variable by reflection
      # and every read of it is one that returns no hash.
      assert_nil type.("::Kept")
      assert_nil type.("::Reflected")
      File.write(File.join(root, "lib/poke.rb"), "class Poke\n  def run(q, n) = q.instance_variable_get(n)\nend\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
      assert_nil type.("::Reflected")
      assert_nil type.("::Kept")
    end
  end
  # The shapes a hash in an instance variable keeps its type in: written
  # as a literal of literals, read only by calls that return no hash, in
  # texts with no reflection. Any other read or write leaves it untyped.
  def test_a_hash_keeps_its_type_only_in_the_listed_shapes
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
      File.write(File.join(root, "lib/sample.rb"), <<~'APP')
        class Held
          def initialize = @held = { "a" => 1 }
          def get = @held["b"]
          def size = @held.size
        end
        class Duped
          def initialize = @duped = { "a" => 1 }
          def get = @duped["b"]
          def copy = @duped.dup
        end
        class Stored
          def initialize = @stored = { "a" => 1 }
          def get = @stored["b"]
          def put(k) = @stored[k] = 2
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
      type = ->(owner) { methods.find { _1["owner"] == owner && _1["name"] == "get" }.fetch("type") }
      assert_equal "::Integer | nil", type.("::Held")
      assert_nil type.("::Duped")
      assert_nil type.("::Stored")
    end
  end

  def test_a_private_reader_reached_through_a_block_or_made_public
    [
      "class Poke\n  def run(q) = q.instance_eval { table }[\"b\"] = \"s\"\nend\n",
      "class Poke\n  def run(q) = q.class.send(:public, *q.class.private_instance_methods(false))\nend\n",
      "class Q\n  public(*private_instance_methods(false))\nend\n",
      "class Poke\n  def run(q)\n    q.define_singleton_method(:t2) { table }\n    q.t2[\"b\"] = \"s\"\n  end\nend\n",
      "class Poke\n  def run(q)\n    q.extend(Module.new { def t2 = table })\n    q.t2[\"b\"] = \"s\"\n  end\nend\n",
      "class Poke\n  def run(q)\n    Q.send(:alias_method, :dsm, :define_singleton_method)\n    q.dsm(:t2) { table }\n    q.t2[\"b\"] = \"s\"\n  end\nend\n",
      "module M2\n  def t2 = table\nend\nclass Poke\n  def run(q)\n    q.extend(M2)\n    q.t2[\"b\"] = \"s\"\n  end\nend\n"
    ].each do |poke|
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "lib"))
        File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
        File.write(File.join(root, "lib/sample.rb"), "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\n  private def table = @h\nend\n")
        File.write(File.join(root, "lib/poke.rb"), poke)
        status, _, err = Shop.sigfactory(root, "init")
        assert_equal 0, status, err
        File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
        status, _, err = Shop.sigfactory(root, "rbs")
        assert_equal 0, status, err
        methods = JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods")
        assert_nil methods.find { _1["owner"] == "::Q" && _1["name"] == "get" }.fetch("type"), poke
      end
    end
  end
# Forwardable reads its accessor by name, so a symbol or string that
# names the variable hands the hash out with no read in the text, and a
# delegator whose accessor the text does not spell may name any.
def test_a_name_of_the_variable_hands_the_hash_out
  held = ->(line) { Sigfactory::CollectionFlow.held_hashes(["class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\n  #{line}\nend\n"]).first }
  assert_equal Set["@h"], held.("def size = @h.size")
  ["def_delegator :@h, :store", "def_delegator \"@h\", :store", "def_delegators :@h, :merge!",
   "instance_delegate [:store] => :@h", "delegate :store, to: :@h", "def_delegator accessor, :store",
   "instance_delegate [:store] => accessor", "def_delegator :\"@\#{name}\", :store"].each do |line|
    assert_empty held.(line), line
  end
end


  # A string of bytes that are not valid UTF-8, such as an image's magic
  # number, names no method; reading it as a name raised EncodingError.
  def test_binary_string_literals
    text = <<~'RUBY'
      class Sniff
        JPEG = "\xFF\xD8\xFF".b
        def initialize
          @seen = { jpeg: false }
        end
        def jpeg?(head) = head.start_with?(JPEG)
        def other(head) = head.__send__("\xFF")
      end
    RUBY
    named = Sigfactory::CollectionFlow.named([text])
    assert_includes named, "\xFF"
    held, = Sigfactory::CollectionFlow.held_hashes([text.sub(/^  def other.*\n/, "")])
    assert_includes held, "@seen"
    assert_empty Sigfactory::CollectionFlow.reflected([text])
  end
end

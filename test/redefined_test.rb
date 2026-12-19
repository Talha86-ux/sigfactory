# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/outline"
require "sigfactory/redefined"

# Redefined names the defs another definition of the same name on the same
# owner may replace. Ruby itself is the judge: a def it does not name must
# be the method a call reaches once the text is loaded.
class RedefinedTest < Minitest::Test
  include Hegel::Syntax::Methods

  PATH = "lib/box.rb"

  # Each form defines x and makes it return its own symbol, but for the
  # reader, which returns nil, and the def of another name.
  FORMS = [
    ->(i) { "def x = :d#{i}" },
    ->(i) { "define_method(:x) { :m#{i} }" },
    ->(i) { "send(:define_method, \"x\") { :s#{i} }" },
    ->(_) { "attr_reader :x" },
    ->(_) { "alias_method :x, :z" },
    ->(_) { "alias x z" },
    ->(_) { "def y = :y" }
  ].freeze

  def places(text) = Sigfactory::Redefined.places({ PATH => text })

  def test_a_def_left_unnamed_is_the_one_ruby_keeps
    Hegel.test(test_cases: 60, seed: 4) do |tc|
      picks = tc.draw(arrays(integers(min_value: 0, max_value: FORMS.size - 1), min_size: 1, max_size: 6))
      name = "RedefinedBox#{tc.draw(integers(min_value: 0, max_value: 1_000_000))}"
      lines = ["class #{name}", "  def z = :z"]
      picks.each { lines << "  #{FORMS.fetch(_1).call(lines.size + 1)}" }
      lines << "end"
      text = "#{lines.join("\n")}\n"
      Object.class_eval(text, PATH, 1)
      returned = Object.const_get(name).new.x if picks.any? { _1 != 6 }
      held = places(text)
      lines.each_with_index do |line, index|
        next unless line.start_with?("  def x")

        number = index + 1
        # A def kept with no reason must be the one a call reaches.
        assert_equal(returned == :"d#{number}", !held.key?([PATH, number]), text)
      end
    ensure
      Object.send(:remove_const, name) if name && Object.const_defined?(name, false)
    end
  end

  def test_the_side_and_the_owner_must_match
    text = <<~RUBY
      class Box
        def x = 1
        def self.y = 1
        class << self
          define_method(:x) { "s" }
        end
      end
      class Crate
        define_method(:y) { "c" }
      end
    RUBY
    assert_empty places(text)
  end

  def test_another_file_counts_whatever_the_order
    first = "class Box\n  def x = 1\nend\n"
    second = "class Box\n  attr_writer :x\n  attr_accessor :x\nend\n"
    found = Sigfactory::Redefined.places({ "a.rb" => first, "b.rb" => second })
    assert_equal({ ["a.rb", 2] => "attr_accessor at b.rb:3 may replace it" }, found)
  end

  def test_a_constant_receiver_and_a_class_eval_block_name_the_owner
    text = <<~RUBY
      module Shop
        class Box
          def x = 1
          def w = 1
        end
        Box.define_method(:x) { "o" }
        ::Shop::Box.class_eval do
          attr_reader :w
        end
      end
    RUBY
    assert_equal [["lib/box.rb", 3], ["lib/box.rb", 4]], places(text).keys.sort
  end

  def test_a_computed_name_or_a_later_body_replaces_any
    computed = "class Box\n  def x = 1\n  NAMES.each { define_method(_1) { 2 } }\nend\n"
    assert_equal ["define_method at lib/box.rb:3 may replace it"], places(computed).values
    sent = "class Box\n  def x = 1\n  send(name, :x)\nend\n"
    assert_equal ["send of a computed name at lib/box.rb:3 may replace it"], places(sent).values
    # A definer in a def runs when the def is called, after the class body.
    later = "class Box\n  def setup\n    self.class.send(:remove_method, :x)\n  end\n  def x = 1\nend\n"
    assert_equal [["lib/box.rb", 5]], places(later).keys
  end

  def test_a_frozen_literal_table_bounds_the_names
    text = <<~TEXT
      class Box
        OPS = [%i[plus + add], %i[minus -]].freeze
        OPS.each { |(name, op, other)| define_method(name) { op } }
        %w[open shut].each { |state| define_method("\#{state}?") { true } }
        def plus = 1
        def help = 1
        def open? = true
        def opened? = true
        def x = 1
      end
    TEXT
    found = places(text)
    assert_equal [["lib/box.rb", 5], ["lib/box.rb", 7]], found.keys.sort
  end

  def test_a_table_that_may_change_bounds_nothing
    thawed = "class Box\n  OPS = [:plus]\n  OPS.each { |name| define_method(name) { 1 } }\n  def help = 1\nend\n"
    assert_equal [["lib/box.rb", 4]], places(thawed).keys
    rewritten = "class Box\n  [:plus].each { |name| name = :help; define_method(name) { 1 } }\n  def help = 1\nend\n"
    assert_equal [["lib/box.rb", 3]], places(rewritten).keys
  end
  # Each case leaves the def at line 2 to a later definition Ruby keeps.
  REPLACED = {
    "prepend named in a list" => "class Box\n  def x = 1\nend\n%i[prepend].each { Box.send(_1, M) }\n",
    "prepend on a receiver the text does not name" => "class Box\n  def x = 1\nend\nmodule M\n  define_method(:y) { 2 }\nend\npick.prepend(M)\n",
    "prepend through an alias" => "class Box\n  def x = 1\nend\nclass Module\n  alias pp prepend\nend\nBox.pp(M)\n",
    "prepend through alias_method" => "class Box\n  def x = 1\nend\nclass Module\n  alias_method :pp, :prepend\nend\nBox.pp(M)\n",
    "prepend_features on the module" => "class Box\n  def x = 1\nend\nmodule M\n  def x = 2\nend\nM.prepend_features(Box)\n",
    "prepend_features in the module" => "class Box\n  def x = 1\nend\nmodule M\n  def x = 2\n  prepend_features(Box)\nend\n",
    "prepend bound to a class" => "class Box\n  def x = 1\nend\nModule.instance_method(:prepend).bind_call(Box, M)\n",
    "prepend as a method object" => "class Box\n  def x = 1\nend\nBox.method(:prepend).call(M)\n",
    "prepend of a module the texts define" => "class Box\n  def x = 1\n  prepend M\nend\nmodule M\n  def x = 2\nend\n",
    "prepend on the constant" => "class Box\n  def x = 1\nend\nmodule M\n  def x = 2\nend\nBox.prepend(M)\n",
    "prepend of a module the texts do not define" => "class Box\n  def x = 1\n  prepend Other\nend\n",
    "prepend of a module that includes another" => "class Box\n  def x = 1\n  prepend M\nend\nmodule M\n  include N\nend\n",
    "prepend of a module something else mixes into" => "class Box\n  def x = 1\n  prepend M\nend\nmodule M\nend\nM.include(N)\n",
    "prepend in a singleton class" => "class Box\n  def self.x = 1\n  class << self\n    prepend M\n  end\nend\nmodule M\n  def x = 2\nend\n",
    "prepend of a new module" => "class Box\n  def x = 1\nend\nBox.prepend(Module.new { define_method(:x) { 2 } })\n",
    "prepend on a receiver the text does not settle" => "class Box\n  def self.x = 1\nend\nobj.prepend(M)\n",
    "prepend on self in a block" => "class Box\n  def x = 1\nend\nmodule M\n  define_method(:x) { 2 }\nend\nhook { prepend M }\n",
    "prepend in a hook" => "class Box\n  def x = 1\nend\nmodule M\n  define_method(:x) { 2 }\n  included { |base| base.prepend(M) }\nend\n",
    "define_method on a constant a text assigns" => "class Box\n  def x = 1\nend\nTarget = flag ? Box : Crate\nTarget.define_method(:x) { 2 }\n",
    "class_eval block on a constant a text assigns" => "class Box\n  def x = 1\nend\nTarget = pick\nTarget.class_eval { define_method(:x) { 2 } }\n",
    "singleton_class.define_method" => "class Box\n  def self.x = 1\nend\nBox.singleton_class.define_method(:x) { 2 }\n",
    "singleton_class.send" => "class Box\n  def self.x = 1\nend\nBox.singleton_class.send(:define_method, :x) { 2 }\n",
    "def on the constant" => "class Box\n  def self.x = 1\nend\ndef Box.x = 2\n",
    "class << the constant" => "class Box\n  def self.x = 1\nend\nclass << Box\n  attr_reader :x\nend\n",
    "instance_eval block" => "class Box\n  def x = 1\nend\nBox.instance_eval { define_method(:x) { 2 } }\n",
    "class_eval string" => "class Box\n  def x = 1\nend\nBox.class_eval(\"def x = 2\")\n",
    "public_send of a module_eval string" => "class Box\n  def x = 1\nend\nBox.public_send(:module_eval, \"def x = 2\")\n",
    "__send__ of instance_eval" => "class Box\n  def x = 1\nend\nBox.__send__(\"instance_eval\") { define_method(:x) { 2 } }\n",
    "class_eval computed string" => "class Box\n  def x = 1\n  class_eval(code)\nend\n",
    "class_eval computed string on another class" => "class Box\n  def x = 1\nend\nclass Crate\nend\nCrate.class_eval(code)\n",
    "eval computed string in another class" => "class Box\n  def x = 1\nend\nclass Crate\n  eval(code)\nend\n",
    "instance_eval computed string at the top" => "class Box\n  def x = 1\nend\nobj.instance_eval(code)\n",
    "send of a literal eval with a computed string" => "class Box\n  def x = 1\nend\nCrate.send(:class_eval, code)\n",
    "computed send with a computed string" => "class Box\n  def x = 1\nend\nCrate.send(name, code)\n",
    "method object of an eval" => "class Box\n  def x = 1\nend\nCrate.method(:class_eval).call(code)\n",
    "alias of an eval" => "class Box\n  def x = 1\nend\nclass Crate\n  class << self\n    alias_method :ce, :class_eval\n  end\nend\nCrate.ce(code)\n",
    "eval in the body" => "class Box\n  def x = 1\n  eval(\"def x = 2\")\nend\n",
    "method object" => "class Box\n  def x = 1\n  method(:define_method).call(:x) { 2 }\nend\n",
    "concern included" => "module Part\n  def x = 1\nend\nmodule Hook\n  included do\n    define_method(:x) { 2 }\n  end\nend\n",
    "delegate" => "class Box\n  def x = 1\n  delegate :x, to: :other\nend\n",
    "delegate with a prefix" => "class Box\n  def other_x = 1\n  delegate :x, to: :other, prefix: true\nend\n",
    "delegate with a computed prefix" => "class Box\n  def any_x = 1\n  delegate :x, to: :other, prefix: name\nend\n",
    "class_attribute" => "class Box\n  def x? = 1\n  class_attribute :x\nend\n",
    "class_attribute on the class" => "class Box\n  def self.x = 1\n  class_attribute :x\nend\n",
    "cattr_accessor" => "class Box\n  def x = 1\n  cattr_accessor :x\nend\n",
    "mattr_writer" => "module Box\n  def self.x=(value)\n    1\n  end\n  mattr_writer :x\nend\n",
    "alias_attribute" => "class Box\n  def x_changed? = 1\n  alias_attribute :x, :y\nend\n",
    "attribute" => "class Box\n  def x = 1\n  attribute :x, :integer\nend\n",
    "module_function before a def" => "module Box\n  def self.x = 1\n  module_function\n  def x = 2\nend\n",
    "send of module_function" => "module Box\n  def self.x = 1\n  send(:module_function)\n  def x = 2\nend\n",
    "computed send before a def" => "module Box\n  def self.x = 1\n  send(name)\n  def x = 2\nend\n",
    "method object of module_function" => "module Box\n  def self.x = 1\n  method(:module_function).call(:x)\nend\n",
    "alias of module_function" => "module Box\n  def self.x = 1\n  def x = 2\n  alias mf module_function\n  mf :x\nend\n",
    "public_instance_method of define_method" => "class Box\n  def x = 1\nend\nModule.public_instance_method(:define_method).bind_call(Box, :x) { 2 }\n",
    "send of instance_method" => "class Box\n  def x = 1\nend\nModule.send(:instance_method, :define_method).bind_call(Box, :x) { 2 }\n",
    "send of public_instance_method" => "class Box\n  def x = 1\nend\nModule.send(:public_instance_method, :define_method).bind_call(Box, :x) { 2 }\n",
    "bind_call of module_function" => "module Box\n  def self.x = 1\n  Module.instance_method(:module_function).bind_call(self)\nend\n",
    "define_method of a method object of module_function" => "module Box\n  def self.x = 1\n  Module.define_method(:mf, Module.instance_method(:module_function))\n  mf :x\nend\n",
    "module_function of a name" => "module Box\n  def self.x = 1\n  def x = 2\n  module_function :x\nend\n",
    "delegate_missing_to" => "class Box\n  def method_missing(*) = 1\n  delegate_missing_to :other\nend\n"
  }.freeze

  def test_each_later_definition_of_the_name_withdraws_the_def
    REPLACED.each do |label, text|
      assert_equal [[PATH, 2]], places(text).keys, label
    end
  end

  # The same macros leave other names, the other side, and defs after
  # them alone.
  KEPT = {
    "prepend of a module without the name" => "class Box\n  def x = 1\n  prepend M\nend\nmodule M\n  def y = 2\nend\n",
    "extend on a self the text does not settle" => "class Box\n  def x = 1\n  prepend M\nend\nmodule M\n  def y = 2\nend\nhook { extend Other }\n",
    "prepend in a class body in a block" => "hook do\n  class Box\n    def x = 1\n    prepend M\n  end\nend\nmodule M\n  def y = 2\nend\n",
    "define_method of a method object of another method" => "module Box\n  def self.x = 1\n  def x = 2\n  define_method(:esc, Kernel.instance_method(:format))\n  esc :x\nend\n",
    "module_function in another body" => "module Box\n  def self.x = 1\n  module_function\n  class Inner\n    def x = 2\n  end\nend\n",
    "delegate of another name" => "class Box\n  def x = 1\n  delegate :y, to: :other\nend\n",
    "delegate with another prefix" => "class Box\n  def x = 1\n  delegate :x, to: :other, prefix: :mine\nend\n",
    "attr on the singleton class of another" => "class Box\n  def self.x = 1\nend\nCrate.singleton_class.define_method(:x) { 2 }\n",
    "a def after the macro" => "class Box\n  cattr_accessor :x\n  def x = 1\nend\n",
    "class_eval string of another name" => "class Box\n  def x = 1\nend\nBox.class_eval(\"def y = 2\")\n",
    # In an instance method self is an object, so a definer it calls on
    # self is the object's own method.
    "definer in an instance method" => "class Box\n  def x = 1\n  def build = define_method(:x)\n  def define_method(name) = name\nend\n",
    "computed send in an instance method" => "class Box\n  def x = 1\n  def relay(name) = send(name)\nend\n",
    # A computed send defines at most the names it passes.
    "computed send with no argument" => "class Box\n  def x = 1\n  def relay(name) = other.__send__(name)\nend\n",
    "computed send of other names" => "class Box\n  def x = 1\n  def relay(name) = other.public_send(name, :y, 1, nil)\nend\n",
    # A local that only holds literal names sends one of them.
    "send of a literal local" => "class Box\n  def x = 1\n  def pick(key, exact)\n    finder = exact ? :[] : :assoc\n    @row.public_send(finder, key)\n  end\nend\n",
    "require of a literal path" => "class Box\n  def x = 1\nend\nrequire \"json\"\n",
    "result with no template" => "class Box\n  def x = 1\nend\nreport.result\n",
    "load of data" => "class Box\n  def x = 1\nend\nMarshal.load(data)\n",
    "run of an example beside a template escape" => "class Box\n  def x = 1\nend\nERB::Util.html_escape(text)\naround { |example| example.run }\n"
  }.freeze

  # A receiver the text does not name may hold any class: a hook's
  # argument, a local, an instance variable, a parameter, what a call
  # returns.
  ANY_OWNER = {
    "hook argument" => "class Box\n  def x = 1\nend\nmodule Hook\n  def self.included(base) = base.define_method(:x) { 2 }\nend\n",
    "local" => "class Box\n  def x = 1\nend\nk = Box\nk.define_method(:x) { 2 }\n",
    "parameter sent a definer" => "class Box\n  def x = 1\nend\ndef patch(k) = k.send(:define_method, :x) { 2 }\n",
    "computed send on an object" => "class Box\n  def x = 1\n  def relay(name, *rest) = other.__send__(name, *rest)\nend\n",
    "computed send of a computed argument" => "class Box\n  def x = 1\n  def relay(name, value) = other.public_send(name, value)\nend\n",
    "computed send of a string" => "class Box\n  def x = 1\nend\ndef pt(m) = Box.send(m, \"def x = 2\")\n",
    "computed send of an interpolated string" => "class Box\n  def x = 1\nend\ndef pt(m, k) = Box.send(m, \"y_\#{k}\")\n",
    "computed send with a block" => "class Box\n  def x = 1\nend\ndef pt(m) = Box.send(m) { define_method(:x) { 2 } }\n",
    "computed send with a block argument" => "class Box\n  def x = 1\nend\ndef pt(m, b) = Box.send(m, &b)\n",
    "literal local holding a string" => "class Box\n  def x = 1\nend\ndef pt(m)\n  code = \"def x = 2\"\n  Box.send(m, code)\nend\n",
    "definer on an instance variable" => "class Box\n  def x = 1\n  def build = @builder.undef_method(:x)\nend\n",
    "block on a parameter" => "class Box\n  def x = 1\nend\ndef hook(klass) = klass.instance_eval { alias_method :x, :to_s }\n",
    "class_eval block on a parameter" => "class Box\n  def x = 1\nend\ndef hook(klass) = klass.class_eval { define_method(:x) { 2 } }\n",
    "superclass" => "class Box\n  def x = 1\nend\nclass Crate < Box\nend\nCrate.superclass.define_method(:x) { 2 }\n",
    "const_get" => "class Box\n  def x = 1\nend\nObject.const_get(:Box).alias_method(:x, :to_s)\n",
    "def on a local" => "class Box\n  def self.x = 1\n  def self.wrap(type)\n    def type.x = 2\n  end\nend\n",
    "send of class_eval with a def in a block" => "class Box\n  def x = 1\nend\nBox.send(:class_eval) { def x = 2 }\n",
    "send of a local written twice" => "class Box\n  def x = 1\n  def pick(key)\n    finder = :assoc\n    finder = key\n    @row.public_send(finder, key)\n  end\nend\n",
    "send of a local a block parameter shadows" => "class Box\n  def x = 1\n  def pick(keys)\n    finder = :assoc\n    keys.each { |finder| @row.public_send(finder, keys) }\n  end\nend\n",
    "literal local naming class_eval with a block" => "class Box\n  def x = 1\nend\ndef pt\n  m = :class_eval\n  Box.send(m) { def x = 2 }\nend\n",
    "literal local naming class_eval with a string" => "class Box\n  def x = 1\nend\ndef pt\n  m = :class_eval\n  Box.send(m, \"def x = 2\")\nend\n",
    "send of a send" => "class Box\n  def x = 1\nend\nBox.send(:send, :define_method, :x) { 2 }\n",
    "send of a method object by a local" => "class Box\n  def x = 1\nend\ndef pt\n  m = :method\n  Box.send(m, :define_method).call(:x) { 2 }\nend\n",
    "send of a method object" => "class Box\n  def x = 1\nend\nBox.send(:method, :define_method).call(:x) { 2 }\n",
    "send of a literal local beside a block" => "class Box\n  def x = 1\n  def pick(key)\n    finder = :assoc\n    run { 1 }\n    @row.public_send(finder, key)\n  end\nend\n",
    "method object held in a local" => "class Box\n  def x = 1\nend\nm = Box.method(:define_method)\nm.call(:x) { 2 }\n",
    "instance method bound later" => "class Box\n  def x = 1\nend\nModule.instance_method(:define_method).bind(Box).call(:x) { 2 }\n",
    "computed send passed a definer name" => "class Box\n  def x = 1\nend\ndef pt(m) = Box.send(m, :define_method).call(:x) { 2 }\n",
    "eval at the top" => "class Box\n  def x = 1\nend\neval(\"class Box; def x = 2; end\")\n",
    "singleton def on an object" => "class Box\n  def x = 1\n  def self.make\n    obj = new\n    def obj.x = 2\n    obj\n  end\nend\n",
    "class << an object" => "class Box\n  def x = 1\n  def self.make\n    obj = new\n    class << obj\n      def x = 2\n    end\n    obj\n  end\nend\n",
    "class << self in an instance method" => "class Box\n  def x = 1\n  def tweak\n    class << self\n      def x = 2\n    end\n  end\nend\n",
    "define_singleton_method on self" => "class Box\n  def x = 1\n  def tweak = define_singleton_method(:x) { 2 }\nend\n",
    "extend of self" => "class Box\n  def x = 1\n  def tweak = extend(Other)\nend\n",
    "extend on an object" => "class Box\n  def x = 1\nend\ndef tweak(obj) = obj.extend(Other)\n",
    "instance_eval of a string on an object" => "class Box\n  def x = 1\nend\ndef tweak(obj) = obj.instance_eval(\"def x = 2\")\n",
    "singleton_class.define_method in an instance method" => "class Box\n  def x = 1\n  def tweak = singleton_class.define_method(:x) { 2 }\nend\n",
    "singleton_class class_eval of a string" => "class Box\n  def self.x = 1\nend\nBox.singleton_class.class_eval(\"def x = 2\")\n",
    "singleton_class class_eval alias_method" => "class Box\n  def self.x = 1\nend\nBox.singleton_class.class_eval { alias_method :x, :to_s }\n",
    "singleton_class class_eval undef_method" => "class Box\n  def self.x = 1\nend\nBox.singleton_class.class_eval { undef_method :x }\n",
    "prepend of a new module in a local" => "class Box\n  def x = 1\nend\nhook do\n  fns = Module.new do\n    def x = 2\n  end\n  on_load { prepend fns }\nend\n",
    "prepend of a new module a call can reach" => "class Box\n  def x = 1\nend\nhook do\n  fns = Module.new do\n    def y = 2\n  end\n  fns.define_method(:x) { 3 }\n  on_load { prepend fns }\nend\n",
    "prepend of a new module written twice" => "class Box\n  def x = 1\nend\nfns = Module.new { def y = 2 }\nfns = Module.new { def x = 2 }\non_load { prepend fns }\n",
    "prepend of a new module with a definer" => "class Box\n  def x = 1\nend\nfns = Module.new do\n  def y = 2\n  alias_method :x, :y\nend\non_load { prepend fns }\n",
    "prepend of a new module whose def defines" => "class Box\n  def x = 1\nend\nfns = Module.new do\n  def y\n    def x = 2\n  end\nend\non_load { prepend fns }\n",
    "eval of an instruction sequence" => "class Box\n  def x = 1\nend\nRubyVM::InstructionSequence.compile(code).eval\n",
    "result of a template" => "class Box\n  def x = 1\nend\nERB.new(code).result\n",
    "load of a computed path" => "class Box\n  def x = 1\nend\nload File.join(dir, name)\n",
    "send of load of a computed path" => "class Box\n  def x = 1\nend\nKernel.send(:load, path)\n",
    "def_method of a template" => "class Box\n  def x = 1\nend\nERB.new(code).def_method(Box, :x)\n",
    "send of eval of an instruction sequence" => "class Box\n  def x = 1\nend\nRubyVM::InstructionSequence.compile(code).send(:eval)\n",
    "alias of load" => "class Box\n  def x = 1\nend\nmodule Kernel\n  alias_method :ld, :load\nend\nld(path)\n",
    "alias of a template result" => "class Box\n  def x = 1\nend\nclass ERB\n  alias_method :go, :result\nend\nERB.new(code).go\n",
    "method object of load" => "class Box\n  def x = 1\nend\nmethod(:load).call(path)\n",
    "load in a string a class_eval runs" => "class Box\n  def x = 1\nend\nCrate.class_eval(\"load(path)\")\n",
    "result of a template in a local" => "class Box\n  def x = 1\nend\ndef go(code)\n  t = ERB.new(code)\n  t.result(binding)\nend\n",
    "result of a template held in an instance variable" => "class Box\n  def x = 1\nend\n@t = ERB.new(code)\ndef go = @t.result\n",
    "result of a template a local hands on" => "class Box\n  def x = 1\nend\nt = ERB.new(code)\nkeep(t)\ndef go(other) = other.result\n",
    "result of a template copied" => "class Box\n  def x = 1\nend\nt = ERB.new(code).dup\nt.result\n",
    "result where a template class is a value" => "class Box\n  def x = 1\nend\nk = Erubi::Engine\nrender_with(k).run\n",
    "result where a string names a template class" => "class Box\n  def x = 1\nend\nObject.const_get(\"ERB\").new(code)\nview.result\n"
  }.freeze

  def test_a_receiver_the_text_does_not_name_may_hold_any_class
    ANY_OWNER.each do |label, text|
      assert_includes places(text).keys, [PATH, 2], label
    end
  end

  # Where the caller decides self: a class method a subclass runs, an
  # instance method `extend` lends a class, one of a subclass of Class.
  CALLER_SELF = {
    "class method on a subclass" => ["class Base\n  def self.mk = define_method(:x) { 2 }\nend\nclass Sub < Base\n  def x = 1\n  mk\nend\n", 5],
    "self.class in a superclass" => ["class Base\n  def go = self.class.define_method(:x) { 2 }\nend\nclass Sub < Base\n  def x = 1\nend\n", 5],
    "module method extended" => ["module Mk\n  def mk = define_method(:x) { 2 }\nend\nclass Box\n  extend Mk\n  def x = 1\n  mk\nend\n", 6],
    "reopened Class" => ["class Class\n  def mk = class_eval(\"def x = 2\")\nend\nclass Box\n  def x = 1\n  mk\nend\n", 5],
    "subclass of Module" => ["class Kind < Module\n  def mk = define_method(:x) { 2 }\nend\nclass Box\n  def x = 1\nend\n", 5],
    "concern class_methods" => ["module C\n  extend ActiveSupport::Concern\n  class_methods do\n    def mk = define_method(:x) { 2 }\n  end\nend\nclass Box\n  include C\n  def x = 1\n  mk\nend\n", 9]
  }.freeze

  def test_a_definer_whose_self_the_caller_decides_reaches_the_callers
    CALLER_SELF.each do |label, (text, line)|
      assert_includes places(text).keys, [PATH, line], label
    end
    unrelated = "class Base\n  def self.mk = define_method(:x) { 2 }\nend\nclass Other\n  def x = 1\nend\n"
    assert_empty places(unrelated)
  end

  # A method_missing that passes the missed call on as it came defines
  # what the call names, which counts where the call is written.
  def test_a_missed_call_passed_on_counts_where_it_is_written
    proxy = "class Box\n  def x = 1\nend\nclass Proxy\n  def method_missing(name, *args, **options, &block) = @target.__send__(name, *args, **options, &block)\nend\n"
    assert_empty places(proxy)
    called = proxy + "Proxy.new.define_method(:x) { 2 }\n"
    assert_includes places(called).keys, [PATH, 2]
    # Its own instance methods' calls on self reach the target too.
    inner = "class Box\n  def x = 1\nend\nclass Proxy\n  def method_missing(name, *args) = @target.send(name, *args)\n  def go = define_method(:x) { 2 }\nend\n"
    assert_includes places(inner).keys, [PATH, 2]
    mixed = "class Box\n  def x = 1\nend\nmodule Passing\n  def method_missing(name, *args) = @target.send(name, *args)\nend\nclass Proxy\n  include Passing\n  def go = define_method(:x) { 2 }\nend\n"
    assert_includes places(mixed).keys, [PATH, 2]
    changed = "class Box\n  def x = 1\nend\nclass Proxy\n  def method_missing(name, *args)\n    name = :define_method\n    @target.send(name, *args)\n  end\nend\n"
    assert_includes places(changed).keys, [PATH, 2]
    added = "class Box\n  def x = 1\nend\nclass Proxy\n  def method_missing(name, *args) = @target.send(name, :x, *args)\nend\n"
    assert_includes places(added).keys, [PATH, 2]
  end

  # A local that only ever holds a literal holds no module.
  def test_a_definer_on_a_literal_local_defines_nothing
    held = "class Box\n  def x = 1\n  def named(name)\n    a = [1]\n    a.attr_reader(:x)\n    a = \"t\"\n    a.public_send(name, \"s\")\n  end\nend\n"
    assert_empty places(held)
    # A symbol's block is made in C and carries no binding.
    symbol = "class Box\n  def x = 1\n  def named(name, rows)\n    a = [1]\n    a.public_send(name, \"s\")\n    rows.map(&:last)\n  end\nend\n"
    assert_empty places(symbol)
    # Code that runs before the read may set the local: a call that passes
    # text, an object, or a block, or one whose value is read (an alias of
    # Kernel#binding anywhere returns the def's binding), and an implicit
    # call such as `===`.
    [
      "    run { 1 }\n",
      "    run(&method(:puts))\n",
      "    binding.local_variable_set(:a, Box)\n",
      "    send(name)\n",
      "    instance_eval(name)\n",
      "    public_send(:instance_eval, name)\n",
      "    :instance_eval.to_proc.call(self, name)\n",
      "    name.call(self, name)\n",
      "    name[self, name]\n",
      "    yield self, name\n",
      "    @um.bind_call(self, name)\n",
      "    @kept = grab\n    helper\n",
      "    case name\n    when @m then nil\n    end\n",
      "    case name\n    in ^@m then nil\n    end\n",
      "    rescue_it rescue @m\n",
      "    b = name\n    b += name\n",
      "    `#{name}`\n"
    ].each do |exposed|
      text = "class Box\n  def x = 1\n  def named(name)\n    a = [1]\n#{exposed}    a.public_send(name, \"s\")\n  end\nend\n"
      assert_includes places(text).keys, [PATH, 2], exposed
    end
    rewritten = "class Box\n  def x = 1\n  def named(name, k)\n    a = [1]\n    a = k\n    a.public_send(name, \"s\")\n  end\nend\n"
    assert_includes places(rewritten).keys, [PATH, 2]
    shadowed = "class Box\n  def x = 1\n  def named(name, ks)\n    a = [1]\n    ks.each { |a| a.public_send(name, \"s\") }\n  end\nend\n"
    assert_includes places(shadowed).keys, [PATH, 2]
  end

  # A module's instance method reaches the classes that extend it, and
  # any class where an extend the texts do not settle may lend it.
  def test_a_module_method_reaches_the_classes_that_extend_it
    kinds = "module Mk\n  def mk(name) = define_method(name) { 2 }\nend\nclass Box\n  extend Mk\n  def x = 1\nend\nclass Other\n  def x = 1\nend\n"
    assert_equal [[PATH, 6]], places(kinds).keys
    included = "module Mk\n  def mk(name) = define_method(name) { 2 }\nend\nmodule Both\n  include Mk\nend\nclass Box\n  extend Both\n  def x = 1\nend\nclass Other\n  def x = 1\nend\n"
    assert_equal [[PATH, 9]], places(included).keys
    lent = kinds + "def lend(object) = object.extend(Mk)\n"
    assert_empty [[PATH, 6], [PATH, 9]] - places(lent).keys
    hooked = kinds + "module Hook\n  def self.included(base)\n    base.extend(Mk)\n  end\nend\n"
    assert_empty [[PATH, 6], [PATH, 9]] - places(hooked).keys
    # Only an extend the texts prove counts; any other form lends.
    [
      "class Other\n  class << self\n    include Mk\n  end\nend\n",
      "Other.singleton_class.include(Mk)\n",
      "module Mk2\nend\nMk2.include(Mk)\nclass Other\n  extend Mk2\nend\n",
      "module Mk2\n  send(:include, Mk)\nend\nclass Other\n  extend Mk2\nend\n",
      "Al = Mk\nclass Other\n  extend Al\nend\n",
      "Other.send(:extend, Mk)\n"
    ].each do |tail|
      assert_includes places(kinds + tail).keys, [PATH, 9], tail
    end
  end

  def test_another_name_or_owner_keeps_the_def
    KEPT.each do |label, text|
      assert_empty places(text), label
    end
  end

  # A module made from plain defs in a local puts only their names ahead,
  # wherever a block prepends it.
  def test_a_new_module_in_a_local_puts_only_its_defs_ahead
    refute_includes places("class Box\n  def x = 1\nend\nhook do\n  fns = Module.new do\n    private\n    def y = super\n  end\n  on_load { prepend fns }\nend\n").keys, [PATH, 2]
  end

  # A prepend on self under a header written as a path reaches the class
  # the header opens, and a new module made in place only its own defs.
  def test_a_prepend_on_self_under_a_path_header_reaches_that_class
    refute_includes places("class Box\n  def x = 1\nend\nclass Lib::Crate\n  prepend Helpers\nend\n").keys, [PATH, 2]
    refute_includes places("class Box\n  def x = 1\nend\nCrate.prepend(Module.new { def y = 2 })\n").keys, [PATH, 2]
    assert_includes places("class Box\n  def x = 1\nend\nobj.prepend(Module.new { def x = 2 })\n").keys, [PATH, 2]
  end

  # A run on a receiver that cannot hold a template the texts made runs
  # no template, beside one that does.
  def test_only_a_receiver_that_holds_a_template_runs_one
    labels = Sigfactory::Redefined.definitions({ PATH => "ERB.new(code).result\naround { |example| example.run }\n" }).map(&:label)
    assert_equal ["result of a template"], labels.grep(/template/)
  end
end

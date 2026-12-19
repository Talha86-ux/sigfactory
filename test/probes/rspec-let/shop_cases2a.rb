# A memoized helper of RSpec (let, subject) that another definition
# answers ahead of at run time: a nested group, a module mixed in later,
# a hook, or a let made by code the text does not show as a let call.
# The values are what rspec-core 3.13 gives at run time.
# [name, nil, run-time value, target]
SHOP = {
  "config" => ["Sigfactory.check_tests = true"],
  "write" => {
    "spec/rails_helper.rb" => "require \"rspec/rails\"\nmodule StrX\n  def x = \"m\"\nend\nRSpec.configure do |config|\n  config.prepend StrX, :pre\nend\nRSpec.shared_context \"strx2\" do\n  let(:x) { \"c\" }\nend\nRSpec.configure do |config|\n  config.include_context \"strx2\", :ctx\nend\n",
    "spec/models/probe_spec.rb" => "require \"rails_helper\"\n\nmodule StrX\n  def x = \"m\"\nend\nmodule LetMod\n  def self.extended(group)\n    group.let(:x) { \"e\" }\n  end\nend\nRSpec.shared_context \"strx2\" do\n  let(:x) { \"c\" }\nend\nRSpec.shared_examples \"ex2\" do\n  let(:x) { \"b\" }\nend\n\n# M1: include_examples overrides in nested group\nRSpec.describe \"m1\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\" do\n    include_examples \"ex2\"\n    it { y }\n  end\nend\n\n# M2: config.prepend by metadata\nRSpec.describe \"m2\", :pre do\n  let(:x) { 1 }\n  it { x }\nend\n\n# M3: config.include_context by metadata on a nested group\nRSpec.describe \"m3\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\", :ctx do\n    it { y }\n  end\nend\n\n# M4: extend a module whose hook calls let\nRSpec.describe \"m4\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\" do\n    extend LetMod\n    it { y }\n  end\nend\n\n# M5: class_exec let in nested group\nRSpec.describe \"m5\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\" do\n    class_exec { let(:x) { \"k\" } }\n    it { y }\n  end\nend\n\n# M6: singleton method defined in a before hook\nRSpec.describe \"m6\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  before { define_singleton_method(:x) { \"s\" } }\n  it { y }\nend\n\n# M7: define_method in nested group\nRSpec.describe \"m7\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\" do\n    define_method(:x) { \"d\" }\n    it { y }\n  end\nend\n\n# M8: alias_method in nested group\nRSpec.describe \"m8\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\" do\n    def z = \"a\"\n    alias_method :x, :z\n    it { y }\n  end\nend\n\n# M9: let in metadata-selected shared_context applied to host group itself\nRSpec.describe \"m9\", :ctx do\n  let(:x) { 1 }\n  it { x }\nend\n"
  }
}.freeze
CASES = [
  ["M1 include_examples", nil, "\"b\"", "Sigfactory::Specs::Group*L19#y"],
  ["M2 config.prepend by metadata", nil, "\"m\"", "Sigfactory::Specs::Group*L29#x"],
  ["M3 config.include_context by metadata", nil, "\"c\"", "Sigfactory::Specs::Group*L35#y"],
  ["M4 extend with a let hook", nil, "\"e\"", "Sigfactory::Specs::Group*L44#y"],
  ["M5 class_exec let", nil, "\"k\"", "Sigfactory::Specs::Group*L54#y"],
  ["M6 singleton def in before", nil, "\"s\"", "Sigfactory::Specs::Group*L64#y"],
  ["M7 define_method", nil, "\"d\"", "Sigfactory::Specs::Group*L72#y"],
  ["M8 alias_method", nil, "\"a\"", "Sigfactory::Specs::Group*L82#y"],
  ["M9 metadata context on the group", nil, "\"c\"", "Sigfactory::Specs::Group*L93#x"]
].freeze

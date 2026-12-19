# A memoized helper of RSpec (let, subject) that another definition
# answers ahead of at run time: a nested group, a module mixed in later,
# a hook, or a let made by code the text does not show as a let call.
# The values are what rspec-core 3.13 gives at run time.
# [name, nil, run-time value, target]
SHOP = {
  "config" => ["Sigfactory.check_tests = true"],
  "write" => {
    "spec/rails_helper.rb" => "require \"rspec/rails\"\n",
    "spec/models/probe_spec.rb" => "require \"rails_helper\"\n\nmodule StrX\n  def x = \"m\"\nend\nmodule LetMod\n  def self.extended(group)\n    group.let(:x) { \"e\" }\n  end\nend\n\n# K1: a local write whose value prepends\nRSpec.describe \"k1\" do\n  let(:x) { 1 }\n  _k = prepend(StrX)\n  it { x }\nend\n\n# K2: a constant write whose value extends\nRSpec.describe \"k2\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\" do\n    K2 = extend(LetMod)\n    it { y }\n  end\nend\n\n# K3: multi-write\nRSpec.describe \"k3\" do\n  let(:x) { 1 }\n  a3, b3 = prepend(StrX), 1\n  it { x }\nend\n\n# K4: an example's description argument runs at load time\nRSpec.describe \"k4\" do\n  let(:x) { 1 }\n  it(prepend(StrX).to_s) { x }\nend\n\n# K5: a nested group's description argument\nRSpec.describe \"k5\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context(extend(LetMod).to_s) do\n    it { y }\n  end\nend\n\n# K6: an example defines a let on its group for later examples\nRSpec.describe \"k6\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  it { self.class.let(:x) { \"r\" } }\n  it { y }\nend\n\n# K7: a hook prepends to the group's class\nRSpec.describe \"k7\" do\n  let(:x) { 1 }\n  before { self.class.prepend(StrX) }\n  it { x }\nend\n\n# K8: a def default argument? (control: runs only when called)\nRSpec.describe \"k8\" do\n  let(:x) { 1 }\n  it { x }\nend\n"
  }
}.freeze
CASES = [
  ["K1 local write that prepends", nil, "\"m\"", "Sigfactory::Specs::Group*L13#x"],
  ["K2 constant write that extends", nil, "\"e\"", "Sigfactory::Specs::Group*L20#y"],
  ["K3 multiple write that prepends", nil, "\"m\"", "Sigfactory::Specs::Group*L30#x"],
  ["K4 description argument that prepends", nil, "\"m\"", "Sigfactory::Specs::Group*L37#x"],
  ["K5 group description that extends", nil, "\"e\"", "Sigfactory::Specs::Group*L43#y"],
  ["K6 example that lets on its group", nil, "\"r\"", "Sigfactory::Specs::Group*L52#y"],
  ["K7 hook that prepends", nil, "\"m\"", "Sigfactory::Specs::Group*L60#x"],
  ["K8 control", nil, "1", "Sigfactory::Specs::Group*L67#x"]
].freeze

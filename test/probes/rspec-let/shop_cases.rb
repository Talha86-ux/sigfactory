# A memoized helper of RSpec (let, subject) that another definition
# answers ahead of at run time: a nested group, a module mixed in later,
# a hook, or a let made by code the text does not show as a let call.
# The values are what rspec-core 3.13 gives at run time.
# [name, nil, run-time value, target]
SHOP = {
  "config" => ["Sigfactory.check_tests = true"],
  "write" => {
    "spec/rails_helper.rb" => "require \"rspec/rails\"\n",
    "spec/models/probe_spec.rb" => "require \"rails_helper\"\n\nmodule StrX\n  def x = \"m\"\nend\n\n# N1: a nested group overrides the parent's let that another let reads\nRSpec.describe Order do\n  let(:x) { 1 }\n  let(:y) { x }\n  describe \"inner\" do\n    let(:x) { \"s\" }\n    it { y }\n  end\nend\n\n# N2: include_context in a nested group redefines the let\nRSpec.shared_context \"strx\" do\n  let(:x) { \"c\" }\nend\nRSpec.describe Customer do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\" do\n    include_context \"strx\"\n    it { y }\n  end\nend\n\n# N3: a module included after the let answers ahead of it\nRSpec.describe \"n3\" do\n  let(:x) { 1 }\n  include StrX\n  it { x }\nend\n\n# N4: prepend\nRSpec.describe \"n4\" do\n  let(:x) { 1 }\n  prepend StrX\n  it { x }\nend\n\n# N5: a nested group includes a module defining the name\nRSpec.describe \"n5\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\" do\n    include StrX\n    it { x; y }\n  end\nend\n\n# N6: a nested def overrides\nRSpec.describe \"n6\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  context \"inner\" do\n    def x = \"d\"\n    it { y }\n  end\nend\n\n# N7: subject overridden by a nested subject, read through a let\nRSpec.describe \"n7\" do\n  subject { 1 }\n  let(:y) { subject }\n  context \"inner\" do\n    subject { \"t\" }\n    it { y }\n  end\nend\n\n# N8: it_behaves_like with a block that overrides\nRSpec.shared_examples \"uses y\" do\n  it { y }\nend\nRSpec.describe \"n8\" do\n  let(:x) { 1 }\n  let(:y) { x }\n  it_behaves_like \"uses y\" do\n    let(:x) { \"b\" }\n  end\nend\n"
  }
}.freeze
CASES = [
  ["N1 nested group let", nil, "\"s\"", "Sigfactory::Specs::Group*L8#y"],
  ["N2 include_context", nil, "\"c\"", "Sigfactory::Specs::Group*L21#y"],
  ["N3 include after let", nil, "\"m\"", "Sigfactory::Specs::Group*L31#x"],
  ["N4 prepend after let", nil, "\"m\"", "Sigfactory::Specs::Group*L38#x"],
  ["N5 nested include, x", nil, "\"m\"", "Sigfactory::Specs::Group*L45#x"],
  ["N5 nested include, y", nil, "\"m\"", "Sigfactory::Specs::Group*L45#y"],
  ["N6 nested def", nil, "\"d\"", "Sigfactory::Specs::Group*L55#y"],
  ["N7 nested subject", nil, "\"t\"", "Sigfactory::Specs::Group*L65#y"],
  ["N8 it_behaves_like block", nil, "\"b\"", "Sigfactory::Specs::Group*L78#y"]
].freeze

# factory_facts_overlay.rb <app> <factories.tsv>: types FactoryBot's strategy
# methods per factory name from what the booted app said
# (factory_facts.rb): the build class, the constructor, the to_create, and those
# of each trait. A factory whose constructor is not FactoryBot's default
# keeps untyped; a to_create other than save! keeps "may be unsaved".
root, tsv = ARGV
rows = File.readlines(tsv, chomp: true).map { _1.split("\t", -1) }
abort "the create strategy is not FactoryBot's own" unless rows.all? { _1[5] == "FactoryBot::Strategy::Create" }
factories = rows.to_h do |name, klass, ctor, to_create, traits, _|
  t = traits.split(" ").map { _1.split(":", 3) }
  [name, { klass:, constructor: ctor != "default", to_create: to_create != "save!",
           trait_constructor: t.any? { _2 != "default" }, trait_to_create: t.any? { _3 != "save!" } }]
end
result = lambda do |f, strategy, traits|
  return nil if f[:constructor] || (traits && f[:trait_constructor])
  m = "::#{f[:klass]}"
  case strategy
  when :build then "(#{m} & #{m}::_Unsaved)"
  when :create then (f[:to_create] || (traits && f[:trait_to_create])) ? "(#{m} & #{m}::_Unsaved)" : m
  when :build_stubbed then m
  end
end
block = "?{ (untyped) -> untyped }"
lines = []
%i[build create build_stubbed].each do |s|
  { "" => nil, "_list" => "::Integer amount", "_pair" => nil }.each do |suffix, amount|
    over = []
    factories.sort.each do |name, f|
      lead = [":#{name}", amount].compact.join(", ")
      wrap = ->(t) { suffix.empty? ? t : "::Array[#{t}]" }
      plain = result.(f, s, false)
      traited = result.(f, s, true)
      over << "(#{lead}, **untyped) #{block} -> #{wrap.(plain)}" if plain
      over << "(#{lead}, *untyped, **untyped) #{block} -> #{wrap.(traited)}" if traited
    end
    generic = suffix == "_list" ? "(untyped name, untyped amount, *untyped traits_and_overrides)" : "(untyped name, *untyped traits_and_overrides)"
    over << "#{generic} #{block} -> untyped"
    lines << "  def #{s}#{suffix}: #{over.join("\n    | ")}"
  end
end
path = "#{root}/sig/sigfactory/factory_bot/syntax/methods.rbs"
text = File.read(path)
targets = lines.map { _1[/def (\w+):/, 1] }
kept = text.lines.reject { |l| targets.include?(l[/^\s*def (\w+):/, 1]) }
File.write(path, kept.join.sub(/^end\s*\z/, lines.join("\n") + "\nend\n"))

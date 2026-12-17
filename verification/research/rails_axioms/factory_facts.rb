# Runs in a booted app with FactoryBot (bin/rails runner, test environment).
# Prints one line for each factory: its name, its build class, where its
# constructor is written ("default" is FactoryBot's own `new`), its
# to_create ("save!" is FactoryBot's default), each trait whose constructor
# or to_create is not the default, and the class of the create strategy.
# factory_facts_overlay.rb reads the lines.
gem_dir = Gem.loaded_specs.fetch("factory_bot").full_gem_path
FactoryBot.find_definitions if FactoryBot.factories.count.zero?

# A Symbol proc has no source location, so `to_create(&:save)` and the
# default `to_create(&:save!)` look the same by place. Its inspect names
# the symbol.
to_create_of = lambda do |factory|
  block = factory.send(:compiled_to_create)
  next "save!" if block.inspect.include?("(&:save!)")

  place = block.source_location&.first
  place ? place.delete_prefix("#{Dir.pwd}/") : block.inspect[/\(&:\w+[!?]?\)/].to_s
end
constructor_of = lambda do |factory|
  place = factory.send(:compiled_constructor).source_location&.first.to_s
  place.start_with?(gem_dir) ? "default" : place.delete_prefix("#{Dir.pwd}/")
end
global = FactoryBot::Internal.traits.map(&:name)
FactoryBot.factories.each do |factory|
  factory.compile
  traits = (factory.definition.defined_traits.map(&:name) + global).uniq.filter_map do |name|
    with = factory.with_traits([name])
    with.compile
    row = [name, constructor_of.(with), to_create_of.(with)]
    row.join(":") unless row[1] == "default" && row[2] == "save!"
  rescue => error
    "#{name}:#{error.class}:#{error.class}"
  end
  puts [factory.name, factory.build_class.name, constructor_of.(factory), to_create_of.(factory),
    traits.join(" "), FactoryBot::Internal.strategy_by_name(:create).name].join("\t")
end

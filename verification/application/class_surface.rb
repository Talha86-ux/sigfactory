# frozen_string_literal: true

# What a loaded class or module answers, as lists of names: the shape a
# generator declares it from when no signature does
# (PortableLibrarySurface.referenced).
# It requires nothing, so a replay can load it after its frameworks without
# a change to what the process has loaded.
module ClassSurface
  def self.names(list) = list.map(&:to_s).uniq.sort

  def self.of(value)
    klass = value.is_a?(Class)
    base = klass ? Object : Module.new
    # The nearest superclass Ruby itself defines, which RBS core declares.
    core = klass ? value.ancestors.grep(Class).drop(1).find { _1.name && !_1.name.include?("::") && Object.const_source_location(_1.name) == [] } : nil
    { kind: klass ? "class" : "module", superclass: klass ? value.superclass&.name : nil, core_superclass: core&.name,
      instance: names(value.public_instance_methods - base.public_instance_methods),
      private_instance: names(value.private_instance_methods - base.private_instance_methods),
      singleton: names(value.singleton_class.public_instance_methods - (klass ? Class : Module).public_instance_methods),
      # A class whose own initialize is not Object's takes what new passes it.
      initializes: klass && ![Object, BasicObject].include?(value.instance_method(:initialize).owner) }
  end
end

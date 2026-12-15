# frozen_string_literal: true

module Pipeline
  # What a loaded class or module answers, as lists of names: the shape a
  # generator declares it from when no signature does
  # (LibrarySurface.referenced).
  # It requires nothing, so a conformance can load it after its frameworks without
  # a change to what the process has loaded.
  module ClassSurface
    def self.names(list) = list.map(&:to_s).uniq.sort

    # The class or module of this name when the process has loaded it. A name
    # that Ruby would load on first use is left alone, so asking loads nothing.
    def self.loaded(name)
      value = name.split("::").inject(Object) do |scope, part|
        return nil unless scope.is_a?(Module) && scope.const_defined?(part, false) && !scope.autoload?(part, false)
        scope.const_get(part, false)
      end
      value if value.is_a?(Module) && value.name == name
    rescue NameError
      nil
    end

    # The public methods of the value's own lists that a file of one of these
    # folders defines, such as the ones a gem added to a class of another
    # library. A method with no file, which C defines, is in no folder.
    def self.defined_under(value, folders)
      # A class that delegates, such as Tempfile, lists methods of the class
      # it stands for and has no method object for some: those are in no file.
      from = lambda do |owner, name|
        file = owner.instance_method(name).source_location&.first
        file && folders.any? { File.expand_path(file).start_with?(_1) }
      rescue NameError
        false
      end
      listed = of(value)
      { instance: listed.fetch(:instance).select { from.(value, _1) },
        singleton: listed.fetch(:singleton).select { from.(value.singleton_class, _1) } }
    end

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
        initializes: klass && own_initialize?(value) }
    end

    # A class that removed initialize, as a socket class does, takes nothing.
    def self.own_initialize?(klass)
      ![Object, BasicObject].include?(klass.instance_method(:initialize).owner)
    rescue NameError
      false
    end
  end
end

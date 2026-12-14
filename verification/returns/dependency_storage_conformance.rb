# frozen_string_literal: true

module DependencyStorageConformance
  def self.check(item, gem, names, scopes)
    return item["rejection"] if item["rejection"]

    owner = item.fetch("owner")
    klass = names[[owner, false]]
    return "no active class" unless Class === klass
    return "custom class construction" unless klass.superclass == Object && klass.method(:new).owner == Class
    return "observed subclass" if scopes.any? do |scope, (_, singleton)|
      !singleton && Class === scope && scope < klass
    end

    readers = item.fetch("readers", [item])
    constructor = klass.instance_method(:initialize)
    path = File.join(Gem.loaded_specs.fetch(gem).full_gem_path, item.fetch("path"))
    return "different source file" unless File.file?(path) && Digest::SHA256.file(path).hexdigest == item.fetch("sha256")
    return "different constructor" unless constructor.owner == klass && constructor.source_location == [path, item.fetch("constructor")]
    accessors = readers.map do |reader|
      name = reader.fetch("reader")
      method = klass.public_instance_method(name)
      return "different reader" unless method.owner == klass &&
        method.source_location == [path, reader.fetch("at")] && method.parameters.empty?
      writer_names = [name, reader.fetch("field", "@#{name}").delete_prefix("@")].uniq
      return "observed writer" if writer_names.any? do |field|
        klass.method_defined?("#{field}=") || klass.private_method_defined?("#{field}=")
      end
      [method, reader.fetch("slot")]
    end

    names = item.fetch("positionals")
    parameters = names.map { [:req, _1.to_sym] }
    parameters.last[0] = :opt if item["default"]
    parameters.concat(item.fetch("keywords").map { [:key, _1.to_sym] })
    return "different parameters" unless constructor.parameters == parameters
    keys = item.fetch("keywords").to_h { [_1.to_sym, true] }
    values = [nil, false, 42, +"word", Object.new]
    count = 0
    accessors.map(&:last).uniq.each do |slot|
      values.each do |value|
        args = Array.new(names.size) { Object.new }
        args[slot] = value
        object = klass.new(*args, **keys)
        accessors.each do |accessor, index|
          actual = accessor.bind_call(object)
          return "different value" unless BasicObject.instance_method(:equal?).bind_call(actual, args[index])
          count += 1
        end
      end
    end
    if item["default"]
      accessor, = accessors.fetch(0)
      args = Array.new(names.size - 1) { Object.new }
      return "different default" unless accessor.bind_call(klass.new(*args)) == item["default"]
    end
    { identity_checks: count, default_checked: !item["default"].nil? }

  rescue NameError, TypeError, ArgumentError => error
    "runtime rejected #{error.class}"
  end

  def self.verify(gems, names, scopes)
    gems.flat_map do |gem|
      gem.fetch("stored", []).map do |item|
        result = check(item, gem.fetch("name"), names, scopes)
        candidate = item.merge("gem" => gem.fetch("name"))
        result.is_a?(String) ? candidate.merge("rejection" => result) : candidate.merge(result)
      end
    end
  end
end

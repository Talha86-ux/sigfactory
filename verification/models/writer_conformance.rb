# frozen_string_literal: true

# Lists, for each model of a booted copy of the target, the writers its own
# class and the modules it mixes in define above Active Record, such as
# Devise's password=. A column writer none of them defines is the one
# Active Record generates. It reads no table: the generated attribute
# methods are left out, so the list does not depend on whether they were
# defined yet. ARGV[0] is the copy's root, booted in its test environment.

require "digest"
require "json"

root = ARGV.fetch(0)
ENV["RAILS_ENV"] = "test"
require File.join(root, "config/environment")
Rails.application.eager_load!

base = ActiveRecord::Base
models = base.descendants.select { _1.name && !_1.abstract_class? && _1.name !~ /\A(?:Active|Action)[A-Z]/ }
rows = models.sort_by(&:name).filter_map do |model|
  path = Object.const_source_location(model.name)&.first
  next unless path&.start_with?(File.join(root, "app/models/"))
  generated = [model.send(:generated_attribute_methods), model.send(:generated_association_methods)]
  above = model.ancestors.take_while { _1 != base } - generated
  writers = above.flat_map { |mod| mod.instance_methods(false) + mod.private_instance_methods(false) }
  # table_name is computed from the class and its inflections; it reads
  # no table either.
  [model.name, { path: path.delete_prefix("#{root}/"), digest: Digest::SHA256.file(path).hexdigest, table: model.table_name,
    writers: writers.map(&:to_s).grep(/=\z/).uniq.sort,
    # Every method the model answers that Active Record::Base does not:
    # what its macros, concerns, and class body define, such as an enum's
    # predicates or a delegated type's readers.
    instance: (model.public_instance_methods - base.public_instance_methods).map(&:to_s).sort,
    private_instance: (model.private_instance_methods - base.private_instance_methods).map(&:to_s).sort,
    singleton: (model.singleton_class.public_instance_methods - base.singleton_class.public_instance_methods).map(&:to_s).sort,
    # method_missing above Active Record could answer any writer.
    missing: above.any? { _1.instance_methods(false).include?(:method_missing) || _1.private_instance_methods(false).include?(:method_missing) },
    # Whether a query on the model, an association's included, adds a
    # default scope: what Active Record's build_default_scope asks, a
    # scope that a macro, a concern, a parent class, or a gem added, or a
    # default_scope class method that is not Active Record's own.
    default_scoped: model.default_scopes.any? || !base.is_a?(model.method(:default_scope).owner) }]
end
puts JSON.pretty_generate(rails: Rails.version, models: rows.to_h)

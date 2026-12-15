# frozen_string_literal: true

# Lists, for each model of a booted copy of the target, the writers its own
# class and the modules it mixes in define above Active Record, such as
# Devise's password=. A column writer none of them defines is the one
# Active Record generates. It reads no table: the generated attribute
# methods are left out, so the list does not depend on whether they were
# defined yet. It also lists the callbacks that can run before the row is
# written, and where the application's code defines each instance method,
# for the walk of the code those callbacks reach (contracts/unsaved_code.rb).
# ARGV[0] is the copy's root, booted in its test environment.

require "digest"
require "json"

root = ARGV.fetch(0)
ENV["RAILS_ENV"] = "test"
require File.join(root, "config/environment")
Rails.application.eager_load!

base = ActiveRecord::Base

# The callbacks of the chains that can run while the row does not exist
# yet, or holds other values than the record: every kind of validate,
# before and after validation, before and around save, create, and
# update, and initialize. The pipeline keeps only the chains and kinds
# that a conformance saw run before the row was written. A filter is a
# method of the record (a Symbol) or a block of the application's code;
# another object, such as a validator, runs its own code with the record
# as an argument, which a walk of calls on self does not follow. Its
# conditions run at the same time, so each is a row of its own.
CHAINS = { validate: %i[before after around], validation: %i[before after], save: %i[before around],
           create: %i[before around], update: %i[before around], initialize: %i[after] }.freeze

def hook_row(chain, kind, filter, root, condition)
  row = { chain: chain.to_s, kind: kind.to_s }
  row[:condition] = condition if condition
  case filter
  when Symbol, String then row.merge(method: filter.to_s)
  when Proc
    path, line = filter.source_location
    row.merge(path: path.delete_prefix("#{root}/"), line:) if path&.start_with?("#{root}/")
  end
end

def hooks(model, root)
  CHAINS.flat_map do |chain, kinds|
    chain_of = model.__callbacks[chain] or next []
    chain_of.flat_map do |callback|
      next [] unless kinds.include?(callback.kind)
      # Active Support keeps the conditions of a callback in these two
      # variables and gives no reader for them.
      conditions = { "if" => callback.instance_variable_get(:@if), "unless" => callback.instance_variable_get(:@unless) }
      [hook_row(chain, callback.kind, callback.filter, root, nil),
       *conditions.flat_map { |side, list| Array(list).map { hook_row(chain, callback.kind, _1, root, side) } }].compact
    end
  end.uniq
end

# Where each instance method of the model is defined, for a method whose
# definition is in the application's code: a call on self finds its def
# through this, across the concerns and parent classes that hold it.
def defined(model, root)
  names = model.public_instance_methods + model.private_instance_methods + model.protected_instance_methods
  names.uniq.sort.filter_map do |name|
    path, line = model.instance_method(name).source_location
    [name.to_s, { path: path.delete_prefix("#{root}/"), line: }] if path&.start_with?("#{root}/")
  end.to_h
end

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
    default_scoped: model.default_scopes.any? || !base.is_a?(model.method(:default_scope).owner),
    hooks: hooks(model, root), defined: defined(model, root) }]
end
puts JSON.pretty_generate(rails: Rails.version, models: rows.to_h)

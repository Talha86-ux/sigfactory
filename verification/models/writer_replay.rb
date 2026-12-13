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
  [model.name, { path: path.delete_prefix("#{root}/"), digest: Digest::SHA256.file(path).hexdigest,
    writers: writers.map(&:to_s).grep(/=\z/).uniq.sort,
    # method_missing above Active Record could answer any writer.
    missing: above.any? { _1.instance_methods(false).include?(:method_missing) || _1.private_instance_methods(false).include?(:method_missing) } }]
end
puts JSON.pretty_generate(rails: Rails.version, models: rows.to_h)

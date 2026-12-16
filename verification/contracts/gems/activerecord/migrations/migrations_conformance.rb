# frozen_string_literal: true

# Runs migrations of its own in the shop alone, on a database in memory:
# one of this version that creates a table and changes it, one of an old
# version that creates a table, and the revert of a change. It notes the
# class of what create_table and change_table yield, where a statement
# the migration does not define goes, and the self of a schema's define
# block. The tables it makes are its own, and go with the database.

require_relative "../../../conformance"

Contracts::Conformance.run("migrations", database: :memory, plan: :required) do |check|
  ActiveRecord::Migration.verbose = false
  name = ->(value) { Module.instance_method(:name).bind_call(value.class) }
  version = ActiveRecord::Migration.current_version
  seen = {}
  current = Class.new(ActiveRecord::Migration[version]) do
    define_method(:change) do
      create_table(:sigfactory_notes) { |t| seen["create_table"] = name.(t) }
      change_table(:sigfactory_notes) { |t| seen["change_table"] = name.(t) }
    end
  end
  old = Class.new(ActiveRecord::Migration[5.2]) do
    define_method(:up) { create_table(:sigfactory_drafts) { |t| seen["old_create_table"] = name.(t) } }
  end
  reverted = Class.new(ActiveRecord::Migration[version]) do
    define_method(:change) { change_table(:sigfactory_notes) { |t| seen["reverted_change_table"] = name.(t) } }
  end
  sent = []
  statements = check.observing do
    connection = ActiveRecord::Base.connection
    connection.singleton_class.prepend(Module.new { define_method(:add_column) { |*arguments, **options| sent << self; super(*arguments, **options) } })
    current.migrate(:up)
    old.migrate(:up)
    reverted.migrate(:down)
    probe = Class.new(ActiveRecord::Migration[version]) { define_method(:up) { add_column(:sigfactory_notes, :body, :string) } }
    defined = ActiveRecord::Migration.method_defined?(:add_column) || ActiveRecord::Migration.private_method_defined?(:add_column)
    answered = probe.new.respond_to?(:add_column)
    probe.migrate(:up)
    { "defined" => defined, "answered" => answered, "sent_to" => sent.map { name.(_1) }.uniq.join(",") }
  end
  schema = check.observing do
    defined = ActiveRecord::Schema[version]
    selves = []
    defined.define { |argument| selves << [self, argument] }
    instance, argument = selves.first
    { "current" => instance.is_a?(ActiveRecord::Migration::Current), "class_methods" => defined.is_a?(ActiveRecord::Schema::Definition::ClassMethods),
      "self_is_argument" => instance.equal?(argument) }
  end
  check.saw(tables: seen, statements:, schema:)
end

# frozen_string_literal: true

# Makes and parses global ids on the locked GlobalID, in a made-up Rails
# application with two models of its own in a database in memory: one with
# a plain key and one with a key of two columns. It hands the contract the
# kind of value each typed method gave, and the URI and the parameter of
# each global id it made.
#
# It runs on the archives: the form installs the locked globalid, base64,
# and uri for a child Ruby, and the Rails of the lock must be installed
# already. A Rails that the lock takes from git is no installed gem, and
# the conformance is then unresolved: another Rails on the gem path
# would answer for a release that the application does not run.

require_relative "../../../conformance"

module GlobalIdConformance
  RAILS = %w[railties activerecord activemodel activesupport actionpack].freeze

  # The kind of a value, in the words of the Lean model.
  def self.kind(value)
    if value.instance_of?(GlobalID) then "gid"
    elsif value.instance_of?(String) then "text"
    elsif value.instance_of?(Array) && value.all? { _1.instance_of?(String) } then "texts"
    elsif value.nil? then "none"
    else raise "A value of no kind of the model: #{value.inspect}"
    end
  end

  def self.raises?(error)
    yield
    false
  rescue error
    true
  end
end

Contracts::Conformance.run("global_id", on: :archives, installed: GlobalIdConformance::RAILS) do |check|
  ENV["RAILS_ENV"] = "test"
  ENV.delete("DATABASE_URL")
  require "base64"
  require "tmpdir"
  require "rails"
  require "active_record/railtie"
  require "global_id/railtie"

  # The application's root is a folder of this run: the folder of the
  # installed gems may be shared with another run, so nothing is written
  # there.
  Dir.mktmpdir("sigfactory-globalid-") do |root|
    Dir.mkdir(File.join(root, "config"))
    File.write(File.join(root, "config/database.yml"), "test:\n  adapter: sqlite3\n  database: ':memory:'\n")
    app = Class.new(Rails::Application)
    GlobalIdConformance.const_set(:Application, app)
    app.config.root = root
    app.config.eager_load = false
    app.config.logger = Logger.new(nil)
    app.config.secret_key_base = "sigfactory-synthetic-global-id-app-secret"
    app.config.global_id.app = "sigfactory-probe"
    app.initialize!

    record = GlobalIdConformance.const_set(:Entry, Class.new(ActiveRecord::Base))
    record.table_name = "globalid_entries"
    composite = GlobalIdConformance.const_set(:Composite, Class.new(record))
    composite.table_name = "globalid_composites"
    composite.primary_key = %i[tenant serial]
    record.establish_connection(adapter: "sqlite3", database: ":memory:")
    record.with_connection do |connection|
      connection.create_table(record.table_name) { _1.string :label }
      connection.create_table(composite.table_name, primary_key: %i[tenant serial]) do |table|
        table.integer :tenant, null: false
        table.string :serial, null: false
      end
      ordinary = record.create!(id: 7, label: "sample")
      multi = composite.create!(tenant: 12, serial: "a/b")

      kinds = Hash.new { |seen, method| seen[method] = [] }
      note = lambda do |method, value|
        kinds[method] |= [GlobalIdConformance.kind(value)]
        value
      end
      samples = { ordinary => "7", multi => ["12", "a/b"] }.map do |model, model_id|
        token, gid = check.observing do
          made = note.("GlobalID::Identification#to_gid_param", model.to_gid_param)
          [made, note.("GlobalID.parse", GlobalID.parse(made))]
        end
        check.holds("a global id of #{model.class.name} comes back from its parameter") do
          gid.instance_of?(GlobalID) && note.("GlobalID#model_id", gid.model_id) == model_id &&
            note.("GlobalID#model_name", gid.model_name) == model.class.name && note.("GlobalID#app", gid.app) == "sigfactory-probe" &&
            note.("GlobalID#to_param", gid.to_param) == token && GlobalID.parse(note.("GlobalID#to_s", gid.to_s)) == gid
        end
        [gid.to_s, token]
      end
      explicit = check.observing { ordinary.to_gid_param(app: "alternative") }
      alternative = GlobalID.parse(explicit)

      identification = File.join(Gem.loaded_specs.fetch("globalid").full_gem_path, "lib/global_id/identification.rb")
      check.holds("to_gid_param of a model is the one of the locked GlobalID::Identification") do
        ordinary.method(:to_gid_param).owner == GlobalID::Identification && ordinary.method(:to_gid_param).source_location&.first == identification
      end
      check.holds("to_gid gives what to_global_id gives") do
        note.("GlobalID::Identification#to_gid", ordinary.to_gid) == note.("GlobalID::Identification#to_global_id", ordinary.to_global_id)
      end
      check.holds("a record with no id raises") { GlobalIdConformance.raises?(URI::GID::MissingModelIdError) { record.new.to_gid_param } }
      check.holds("no app raises") { GlobalIdConformance.raises?(ArgumentError) { ordinary.to_gid_param(app: nil) } }
      check.holds("a text that is no encoding parses to nil") { note.("GlobalID.parse", GlobalID.parse("!")).nil? }
      check.holds("a URI with no model parses to nil") { note.("GlobalID.parse", GlobalID.parse("gid://sigfactory-probe/")).nil? }
      check.holds("a global id parses to itself") { GlobalID.parse(alternative).equal?(alternative) }
      check.holds("the app of the call is the app of the global id") { alternative.app == "alternative" && alternative.model_id == "7" }
      check.holds("a plain key is one text") { GlobalID.parse(samples.first.last).model_id == "7" }
      check.holds("a key of two columns is a list of texts") { GlobalID.parse(samples.last.last).model_id == ["12", "a/b"] }

      check.saw(kinds: kinds.transform_values(&:sort), samples: samples + [[alternative.to_s, explicit]])
    end
  end
end

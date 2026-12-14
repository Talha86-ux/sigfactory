# frozen_string_literal: true

# Activate the exact encoder and GlobalID archives in a synthetic Rails app.
require "digest"
require "json"

module GlobalIDConformance
  def self.run_application(plan, root)
    # The synthetic app runs on the Rails of the lock, or the conformance says
    # nothing: a newer or older Rails on the gem path would answer for the
    # app's own release. A Rails that the lock takes from git is not a gem
    # here.
    plan.fetch("rails", {}).each do |name, version|
      begin
        gem name, "= #{version}"
      rescue Gem::LoadError
        return { unresolved: "the locked #{name} #{version} is not installed as a gem" }
      end
    end
    plan.fetch("sources").values.map { _1.fetch("gem") }.uniq.each do |id|
      name, version = id.split("-", 2)
      gem name, "= #{version}"
    end
    require "base64"
    require "rails"
    require "active_record/railtie"
    require "global_id/railtie"

    app = Class.new(Rails::Application)
    const_set(:Application, app)
    app.config.root = root
    app.config.eager_load = false
    app.config.logger = Logger.new(nil)
    app.config.secret_key_base = "sigfactory-synthetic-global-id-app-secret"
    app.config.global_id.app = "sigfactory-probe"
    app.initialize!
    unless plan.fetch("sources").all? do |path, entry|
      gem = Gem.loaded_specs.values.find { _1.full_name == entry.fetch("gem") }
      gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == entry.fetch("sha256")
    end
      return { unresolved: "loaded GlobalID sources differ from the locked archives" }
    end

    record = const_set(:Entry, Class.new(ActiveRecord::Base))
    record.table_name = "globalid_entries"
    composite = const_set(:Composite, Class.new(record))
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
      types = { ordinary => "7", multi => ["12", "a/b"] }
      samples = types.map do |model, model_id|
        token = model.to_gid_param
        gid = GlobalID.parse(token)
        unless gid.instance_of?(GlobalID) && gid.model_id == model_id && gid.model_name == model.class.name &&
            gid.app == "sigfactory-probe" && gid.to_param == token && GlobalID.parse(gid.to_s) == gid
          raise "Invalid GlobalID round trip"
        end
        [gid.to_s, token]
      end
      explicit = ordinary.to_gid_param(app: "alternative")
      alternative = GlobalID.parse(explicit)
      checks = {
        mixin: ordinary.method(:to_gid_param).owner == GlobalID::Identification &&
          ordinary.method(:to_gid_param).source_location&.first == File.join(Gem.loaded_specs.fetch("globalid").full_gem_path, "lib/global_id/identification.rb"),
        alias_match: ordinary.to_gid == ordinary.to_global_id,
        missing_id: raises?(URI::GID::MissingModelIdError) { record.new.to_gid_param },
        missing_app: raises?(ArgumentError) { ordinary.to_gid_param(app: nil) },
        bad_encoding: GlobalID.parse("!").nil?,
        bad_uri: GlobalID.parse("gid://sigfactory-probe/").nil?,
        accepts_gid: GlobalID.parse(alternative).equal?(alternative),
        argument_app: alternative.app == "alternative" && alternative.model_id == "7",
        scalar: GlobalID.parse(samples.first.last).model_id == "7",
        composite: GlobalID.parse(samples.last.last).model_id == ["12", "a/b"]
      }
      raise "Unexpected GlobalID behavior #{checks}" unless checks.values.all?
      plan.except("rails").merge(checks:, samples: samples + [[alternative.to_s, explicit]])
    end
  end

  def self.raises?(kind)
    yield
    false
  rescue kind
    true
  end

  def self.run(lock_file, cache)
    require "open3"
    require "tmpdir"
    require "rubygems/installer"
    require_relative "../dependencies/inventory"
    require_relative "../dependencies/installed_archives"
    require_relative "portable_global_id"
    plan = PortableGlobalID.plan(File.binread(lock_file), cache)
    return plan if plan[:unresolved]
    require "bundler"
    locked = Bundler::LockfileParser.new(File.read(lock_file)).specs.to_h { [_1.name, _1.version.to_s] }
    rails = %w[railties activerecord activemodel activesupport actionpack].to_h { [_1, locked[_1]] }.compact
    ids = plan.fetch(:sources).values.map { _1.fetch(:gem) }.uniq
    # The synthetic app goes to a folder of this run: the folder of
    # installed gems may be shared with another run, so nothing is written
    # there.
    Dir.mktmpdir("sigfactory-globalid-") do |scratch|
      app = File.join(scratch, "app")
      Dir.mkdir(app)
      Dir.mkdir(File.join(app, "config"))
      File.write(File.join(app, "config/database.yml"), "test:\n  adapter: sqlite3\n  database: ':memory:'\n")
      output, status = InstalledArchives.within(ids.map { File.join(cache, "#{_1}.gem") }) do |root|
        Bundler.with_unbundled_env do
          # The methods the child runs count for this conformance (run_evidence.rb).
          command = [{ "GEM_PATH" => ([root] + Gem.path).uniq.join(File::PATH_SEPARATOR), "RAILS_ENV" => "test",
            "DATABASE_URL" => nil }, RbConfig.ruby, __FILE__, "--conformance", app]
          command = RunEvidence.child(*command) if defined?(RunEvidence)
          Open3.capture2(*command, stdin_data: JSON.generate(plan.merge(rails:)))
        end
      end
      raise "Locked GlobalID conformance failed" unless status.success?
      JSON.parse(output)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  result = if ARGV.first == "--conformance"
    GlobalIDConformance.run_application(JSON.parse($stdin.read), ARGV.fetch(1))
  else
    GlobalIDConformance.run(*ARGV)
  end
  puts JSON.pretty_generate(result)
end

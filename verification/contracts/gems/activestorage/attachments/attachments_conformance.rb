# frozen_string_literal: true

# Calls has_one_attached and has_many_attached on a model of its own, in
# a made-up Rails application of the locked archives, then reads the
# proxies: each reader is its class and not nil, attached? is false with
# nothing attached and true after attach. It hands the contract those
# facts and the names each proxy answers.
#
# The shop does not load the Active Storage railtie, so this runs on the
# archives. A conformance on the archives boots no application of the
# form, and so cannot ask for database: :memory: it opens a database in
# memory of its own.

require_relative "../../../conformance"

module AttachmentsConformance
  def self.answers(object)
    names = object.public_methods
    # One and Many answer through method_missing, which public_methods
    # leaves out: One to the attachment, Many to the attachments and blobs.
    names += ActiveStorage::Attachment.public_instance_methods if object.is_a?(ActiveStorage::Attached::One)
    if object.is_a?(ActiveStorage::Attached::Many)
      names += object.attachments.public_methods
      names += object.blobs.public_methods
    end
    (names - Object.instance_methods).map(&:to_s)
      .grep(/\A[A-Za-z_]\w*[?!=]?\z/).uniq.sort - %w[method_missing]
  end
end

Contracts::Conformance.run("attachments", on: :archives, dependencies_of: %w[rails sqlite3], plan: :required) do |check|
  ENV["RAILS_ENV"] = "test"
  require "tmpdir"
  require "fileutils"
  require "stringio"
  require "rails"
  require "active_record/railtie"
  require "active_storage/engine"

  Dir.mktmpdir("sigfactory-attachments-") do |root|
    Dir.mkdir(File.join(root, "config"))
    File.write(File.join(root, "config/database.yml"), "test:\n  adapter: sqlite3\n  database: \":memory:\"\n")
    FileUtils.mkdir_p(File.join(root, "tmp/storage"))
    app = Class.new(Rails::Application)
    AttachmentsConformance.const_set(:Application, app)
    app.config.root = root
    app.config.eager_load = false
    app.config.logger = Logger.new(nil)
    app.config.secret_key_base = "sigfactory-synthetic-attachments-app-secret"
    app.config.active_storage.service = :local
    app.config.active_storage.service_configurations = {
      "local" => { "service" => "Disk", "root" => File.join(root, "tmp/storage") }
    }
    # The default processor is mini_magick, and a lock such as Writebook's
    # still holds mini_magick 4, which Active Storage 8 refuses. This
    # conformance never transforms an image.
    app.config.active_storage.variant_processor = :disabled
    app.initialize!

    ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    ActiveRecord::Schema.verbose = false
    ActiveRecord::Schema.define do
      create_table :active_storage_blobs do |t|
        t.string :key, null: false
        t.string :filename, null: false
        t.string :content_type
        t.text :metadata
        t.string :service_name, null: false
        t.bigint :byte_size, null: false
        t.string :checksum
        t.datetime :created_at, null: false
        t.index [:key], unique: true
      end
      create_table :active_storage_attachments do |t|
        t.string :name, null: false
        t.references :record, null: false, polymorphic: true, index: false
        t.references :blob, null: false
        t.datetime :created_at, null: false
        t.index %i[record_type record_id name blob_id], unique: true, name: "index_active_storage_attachments_uniqueness"
      end
      create_table :sigfactory_portraits do |t|
        t.string :label
      end
    end

    portrait = AttachmentsConformance.const_set(:Portrait, Class.new(ActiveRecord::Base) do
      self.table_name = "sigfactory_portraits"
      has_one_attached :avatar
      has_many_attached :photos
    end)

    storage = Gem.loaded_specs.fetch("activestorage").full_gem_path
    check.holds("the macros and attached? are the ones of the locked files") do
      portrait.method(:has_one_attached).source_location&.first == File.join(storage, "lib/active_storage/attached/model.rb") &&
        portrait.method(:has_many_attached).source_location&.first == File.join(storage, "lib/active_storage/attached/model.rb") &&
        ActiveStorage::Attached::One.instance_method(:attached?).source_location&.first == File.join(storage, "lib/active_storage/attached/one.rb") &&
        ActiveStorage::Attached::Many.instance_method(:attached?).source_location&.first == File.join(storage, "lib/active_storage/attached/many.rb")
    end

    seen = check.observing do
      record = portrait.create!(label: "plain")
      one = record.avatar
      many = record.photos
      empty = {
        "one_is_one" => one.instance_of?(ActiveStorage::Attached::One),
        "many_is_many" => many.instance_of?(ActiveStorage::Attached::Many),
        "one_missing" => one.nil?,
        "many_missing" => many.nil?,
        "empty_one" => one.attached?,
        "empty_many" => many.attached?
      }
      blob = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("ink"), filename: "ink.txt", content_type: "text/plain"
      )
      record.avatar.attach(blob)
      record.photos.attach(blob)
      empty.merge(
        "filled_one" => record.avatar.attached?,
        "filled_many" => record.photos.attached?,
        "one_methods" => AttachmentsConformance.answers(record.avatar),
        "many_methods" => AttachmentsConformance.answers(record.photos)
      )
    end
    check.holds("each reader is its proxy and not nil, and attached? follows the blob") do
      seen.values_at("one_is_one", "many_is_many", "filled_one", "filled_many").all? &&
        seen.values_at("one_missing", "many_missing", "empty_one", "empty_many").none?
    end
    check.holds("each proxy answers attached?") do
      seen.fetch("one_methods").include?("attached?") && seen.fetch("many_methods").include?("attached?")
    end
    check.saw(**seen.transform_keys(&:to_sym))
  end
end

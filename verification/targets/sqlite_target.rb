# frozen_string_literal: true

# Check the pinned files before reusing a prepared app. Read the database
# settings as data, without evaluating the target's ERB or booting Rails.
require "yaml"

module SQLiteTarget
  FILES = { "lobsters" => "database.yml.sample", "writebook" => "database.yml" }.freeze

  def self.check(target, root: __dir__)
    dir = File.join(root, target)
    path = File.join(dir, "config", FILES.fetch(target))
    lock = File.read(File.join(dir, "Gemfile.lock"))
    databases = YAML.safe_load_file(path, aliases: true).fetch("test")
    sqlite = databases.is_a?(Hash) && !databases.empty? && databases.values.all? do |config|
      config.is_a?(Hash) && config["adapter"] == "sqlite3" && !config.key?("url")
    end
    return if sqlite && lock.match?(/^    sqlite3 \(/) && !lock.match?(/^    pg \(/)

    raise "Check the Postgres service in target.yml before measuring #{target}: expected only SQLite test databases and no pg gem"
  end
end

SQLiteTarget.check(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__

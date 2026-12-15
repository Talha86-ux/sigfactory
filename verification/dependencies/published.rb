# frozen_string_literal: true

# Ask RubyGems for one precise archive. Callers decide which archives
# to install and which checksums belong in a copy of a lock.
require "json"
require "net/http"

module Published
  def self.digest(name, version, platform)
    # Without a platform, RubyGems answers any platform of the version.
    uri = URI("https://rubygems.org/api/v2/rubygems/#{name}/versions/#{version}.json?platform=#{platform}")
    response = Net::HTTP.get_response(uri)
    raise "RubyGems has no #{name} #{version} #{platform}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    body = JSON.parse(response.body)
    raise "RubyGems answered another platform for #{name}" unless body.fetch("platform") == platform

    body.fetch("sha")
  end
end

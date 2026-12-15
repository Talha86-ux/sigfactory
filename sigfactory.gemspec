# frozen_string_literal: true

require_relative "lib/sigfactory/version"

Gem::Specification.new do |spec|
  spec.name = "sigfactory"
  spec.version = Sigfactory::VERSION
  spec.authors = ["meganemura"]
  spec.summary = "Generate RBS signatures and JSON facts from Rails models."
  spec.description = "Generate RBS signatures and JSON facts from Rails models. Steep checks your app against the signatures. Lean 4 experiments use both outputs to check enum types."
  spec.homepage = "https://github.com/meganemura/sigfactory"
  spec.license = "MIT"
  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }
  spec.required_ruby_version = ">= 3.4.0"
  spec.files = Dir["lib/**/*.rb", "lib/**/*.json", "sig/manifest.yaml", "sig/**/*.rbs", "exe/*", "README.md", "README.ja.md", "CHANGELOG.md", "LICENSE"]
  spec.bindir = "exe"
  spec.executables = ["sigfactory"]
  # `sigfactory check` reads Steep's type check service in process, and that
  # service is not a public API, so one minor version is allowed. rbs and
  # prism come with it.
  spec.add_dependency "steep", ">= 2.1.0", "< 2.2"
end

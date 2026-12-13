# frozen_string_literal: true

module ArchiveActivation
  def self.activate(activation)
    home = File.join(File.dirname(activation), "gems")
    Gem.use_paths(home, [home, *Gem.path])
    pins = File.readlines(activation, chomp: true).to_h do |line|
      name, id, mode, digest = line.split("\t", -1)
      raise "Invalid activation record" unless name&.match?(/\A[a-zA-Z0-9_.-]+\z/) && id&.match?(/\A[a-zA-Z0-9_.-]+\z/) &&
        %w[installed archive verifier].include?(mode) && (digest == "-" || digest&.match?(/\A[0-9a-f]{64}\z/))
      [name, { id:, mode:, digest: }]
    end
    pins.each do |name, entry|
      id = entry.fetch(:id)
      loaded = Gem.loaded_specs[name]
      raise "Already loaded #{loaded.full_name} before #{id}" if loaded && loaded.full_name != id
      next if loaded

      choices = Gem::Specification.find_all_by_name(name).select { _1.full_name == id && Gem::Platform.match_spec?(_1) }
      spec = if entry.fetch(:mode) == "archive"
               choices.find { _1.base_dir == home }
             else
               choices.first
             end
      raise "Missing activation #{id}" unless spec
      spec.activate
    end
    pins
  end
end

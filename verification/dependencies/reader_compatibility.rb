# frozen_string_literal: true

module ReaderCompatibility
  def self.alternatives(type)
    type.split(" | ").flat_map { _1 == "bool" ? %w[true false] : [_1] }
  end

  def self.accepts?(base, override)
    (alternatives(override) - alternatives(base)).empty?
  end

  def self.shape(method)
    parameters = method.fetch("parameters").map do |kind, name|
      %w[keyreq key].include?(kind) ? [kind, name] : [kind]
    end
    [parameters, method.dig("evidence", "projection"), method.dig("evidence", "indexed", "slot")]
  end
end

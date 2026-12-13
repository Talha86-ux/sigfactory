# frozen_string_literal: true

# Specialize an inherited factory at each verified subclass. Keep the
# table identity and the stored payload as independent type information.
require "json"
require "digest"
require "prism"

module IdSignatures
  # The class guard and string parser are shop-specific. Require a new
  # review for any change before trusting their order or their semantics.
  REVIEWED = "0ea523f0874b33bcc75dcfb70d0fe7996e23454c46df7ed146285706a34b99e9"

  def self.replace(text, before, after)
    raise "Missing or duplicate #{before}" unless text.scan(before).size == 1
    text.sub(before) { after }
  end

  def self.factory?(node)
    node.is_a?(Prism::DefNode) && node.name == :[] && node.receiver.is_a?(Prism::SelfNode) &&
      node.parameters&.compact_child_nodes&.size == 1 &&
      node.parameters.requireds.first.is_a?(Prism::RequiredParameterNode) &&
      node.body&.body&.one? && (call = node.body.body.first).is_a?(Prism::CallNode) &&
      !call.receiver && call.name == :new && !call.block && call.arguments&.arguments&.one? &&
      (value = call.arguments.arguments.first).is_a?(Prism::LocalVariableReadNode) &&
      value.name == node.parameters.requireds.first.name
  end

  def self.codec(key)
    <<~RBS
      interface ::#{key}::_Codec
        def cast: [A] (::#{key}[A]) -> ::#{key}[A]
                | (::Integer) -> ::#{key}[::Integer]
                | (::String) -> ::#{key}[::Integer]?
                | (nil) -> nil
        def serialize: [A] (::#{key}[A]) -> A
                     | (::Integer) -> ::Integer
                     | (::String) -> ::Integer?
                     | (nil) -> nil
        def deserialize: (::Integer | ::String) -> ::#{key}[::Integer]
                       | (nil) -> nil
      end
    RBS
  end

  def self.specialize(models, scopes, keys)
    keys.each do |key|
      raise unless key.match?(/\A[A-Z]\w*::Id\z/)
      # In previous environments these usages denote database id values.
      header = "class ::#{key} < ::TypedId[::Integer]"
      new_header = "class ::#{key}[T] < ::TypedId[T]"
      models = replace(models, header, new_header)
      models = models.gsub(/::#{Regexp.escape(key)}(?![\w:\[])/) { "::#{key}[::Integer]" }
      type = "::TypedId::Type[singleton(::#{key})]"
      old = "class ::#{key}\n  def self.type: () -> #{type}\nend"
      updated = <<~RBS.chomp
        class ::#{key}[T]
          def self.new: [A] (A) -> ::#{key}[A]
          def self.[]: [A] (A) -> ::#{key}[A]
          def self.type: () -> (#{type} & ::#{key}::_Codec)
        end
      RBS
      scopes = replace(scopes, old, updated) + "\n" + codec(key)
    end
    scopes = replace(scopes, "class ::TypedId::Type[K < ::Class]", "class ::TypedId::Type[K < singleton(::TypedId)]")
    scopes += <<~RBS

      class ::TypedId[T]
        def self.[]: [A] (A) -> ::TypedId[A]
      end

      class ::TypedId::Type[K < singleton(::TypedId)]
        def type: () -> :integer
        def cast: (::Integer | ::String | nil) -> ::TypedId[::Integer]?
        def serialize: (::Integer | ::String | nil) -> ::Integer?
        def deserialize: (::Integer | ::String | nil) -> ::TypedId[::Integer]?
      end
    RBS
    { "key_models.rbs" => models, "key_scopes.rbs" => scopes }
  end

  def self.generate(root)
    trace = JSON.parse(File.read("#{root}/id_trace.json"))
    verified = JSON.parse(File.read("#{root}/app/constructors.json")).fetch("verified")
    item = verified.find { _1["owner"] == "TypedId" }
    code = File.read(File.expand_path("../../test/fixture/shop/#{item.fetch('path')}", __dir__))
    raise unless [trace["source"], item["sha256"], Digest::SHA256.hexdigest(code)].all? { _1 == REVIEWED }
    factories = Prism.parse(code).value.statements.body.first.body.body.select { factory?(_1) }
    raise unless factories.one? && trace.fetch("rows").all? { _1.dig("lines", "[]") == factories.first.location.start_line }
    keys = trace["rows"].map { _1.fetch("key") }
    raise unless keys == item.fetch("subclasses").sort && keys.size == 2
    files = specialize(File.read("#{root}/app/models.rbs"), File.read("#{root}/scoped.rbs"), keys)
    files.each do |name, contents|
      raise if contents.include?("untyped")
      File.write("#{root}/#{name}", contents)
    end
    report = { keys:, source: REVIEWED, signatures: files.transform_values { Digest::SHA256.hexdigest(_1) },
               assumptions: ["Stable factory and reader definitions", "No subclasses of concrete keys",
                             "Successful conversions only", "Ordinary Ruby string and integer behavior",
                             "Database-backed ids have integer payloads"] }
    File.write("#{root}/id_rule.json", JSON.pretty_generate(report))
  end
end

IdSignatures.generate(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__

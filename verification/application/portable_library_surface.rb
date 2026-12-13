# frozen_string_literal: true

require "json"
require "rbs"
require_relative "../web/portable_application"

# The contracts declare Rails classes, and model relations as interfaces,
# with only the methods they type. Those declarations are closed, so every
# other method the class answers would be refused. This adds each method the
# replay saw on the locked Rails, untyped, to each of those declarations that
# does not declare it. It adds no class the signature does not declare.
module PortableLibrarySurface
  INTERFACES = { "_Query" => "query", "_Rows" => "rows" }.freeze

  def self.declared(decls)
    decls.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition)
      .group_by(&:kind).transform_values { |defs| defs.map { _1.name.to_s } }
  end

  # The names a class answers from the signature: its own declarations, its
  # superclasses', and the modules any of them include or extend. An untyped
  # method on the class would hide a typed one from any of those.
  def self.answered(decls, name)
    by_name = decls.select { _1.respond_to?(:members) }.group_by { _1.name.to_s }
    seen = []
    queue = [name]
    names = Hash.new { |hash, key| hash[key] = [] }
    until queue.empty?
      current = queue.shift
      next if seen.include?(current)
      seen << current
      owned = by_name.fetch(current, [])
      declared(owned).each { |kind, list| names[kind].concat(list) }
      owned.each do |decl|
        queue << decl.super_class.name.to_s if decl.respond_to?(:super_class) && decl.super_class
        decl.members.each do |member|
          case member
          when RBS::AST::Members::Include then queue << member.name.to_s
          when RBS::AST::Members::Extend
            declared(by_name.fetch(member.name.to_s, [])).fetch(:instance, []).each { names[:singleton] << _1 }
          end
        end
      end
    end
    names
  end

  def self.private_untyped(names, declared)
    (names.uniq - declared).grep(/\A[A-Za-z_]\w*[?!=]?\z/).sort.map { "  private def #{_1}: #{PortableApplication::UNTYPED}\n" }.join
  end

  def self.render(signature, output)
    path = File.join(output, "library_surface_observations.json")
    return [signature, { unresolved: "no Rails surface replay" }] unless File.file?(path)
    observation = JSON.parse(File.read(path))
    return [signature, { unresolved: observation["unresolved"] }] if observation["unresolved"]
    decls = RBS::Parser.parse_signature(signature).last
    text = signature.dup
    added = +""
    counts = {}
    observation.fetch("classes").each do |name, methods|
      owned = decls.select { _1.is_a?(RBS::AST::Declarations::Class) && _1.name.to_s == "::#{name}" }
      next if owned.empty?
      have = answered(decls, "::#{name}")
      instance = have.fetch(:instance, [])
      body = PortableApplication.untyped(methods.fetch("instance"), instance) +
        private_untyped(methods.fetch("private_instance"), instance + methods.fetch("instance")) +
        PortableApplication.untyped(methods.fetch("singleton"), have.fetch(:singleton, []), "self.")
      counts[name] = body.lines.size
      added << "class ::#{name}\n#{body}end\n" unless body.empty?
    end
    decls.grep(RBS::AST::Declarations::Interface).group_by { _1.name.to_s }.each do |name, owned|
      key = INTERFACES[name.split("::").last]
      next unless key
      body = PortableApplication.untyped(observation.fetch("interfaces").fetch(key), declared(owned).fetch(:instance, []))
      counts[key] = (counts[key] || 0) + body.lines.size
      # An interface cannot be reopened, so its methods go into its one declaration.
      header = "interface #{name}\n"
      raise "Interface #{name} is not declared once" unless owned.one? && text.scan(header).one?
      text.sub!(header) { header + body }
    end
    [text + added, { versions: observation.fetch("versions"), added: counts,
      assumptions: ["a method a gem or the app adds at boot is not listed and stays refused"] }]
  end
end

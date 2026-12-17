# Writes sig/r5_spawn.rbs into a checked copy: the spawn axiom, one table
# for every model. A spawn method clones its receiver's relation and
# changes one clause, so its result is the receiver's relation kind.
#   Spawn(singleton(M)) = Spawn(M relation) = Spawn(M proxy) = M relation
# (the proxy's result is an association relation at run time; the
# prototype writes M relation, which every association relation of M
# answers, see the journal). A member the generated RBS already declares
# on a class is left alone.
require "rbs"
root = ARGV.fetch(0)
R = "%{r}"
SPAWN = {
  "limit" => "(::Integer?) -> #{R}", "offset" => "(::Integer?) -> #{R}",
  "distinct" => "(?untyped) -> #{R}", "all" => "() -> #{R}",
  "readonly" => "(?untyped) -> #{R}", "lock" => "(?untyped) -> #{R}",
  "reverse_order" => "() -> #{R}", "unscope" => "(*untyped, **untyped) -> #{R}",
  "references" => "(*(::Symbol | ::String)) -> #{R}", "strict_loading" => "(?untyped) -> #{R}",
  "annotate" => "(*::String) -> #{R}", "from" => "(untyped, ?(::String | ::Symbol)) -> #{R}",
  "extending" => "(*::Module) ?{ () -> void } -> #{R}",
  "merge" => "(::Array[untyped]) -> ::Array[%{m}] | (untyped) -> #{R}",
  "with_recursive" => "(*untyped, **untyped) -> #{R}", "with" => "(*untyped, **untyped) -> #{R}",
  "in_order_of" => "(untyped, ::Array[untyped], ?filter: bool) -> #{R}",
  "first_or_initialize" => "() ?{ (%{m}) -> void } -> (%{m} & %{m}::_Unsaved)",
  "first_or_create" => "() ?{ (%{m}) -> void } -> %{m}", "first_or_create!" => "() ?{ (%{m}) -> void } -> %{m}"
}
NOT_ON_CLASS = %w[reverse_order].freeze # Querying does not delegate it (receiver_kinds.rb)
BANG = %w[joins! where! order! limit! includes! references! select! group!].freeze
declared = Hash.new { |h, k| h[k] = { instance: [], singleton: [] } }
models = []
Dir[File.join(root, "sig/**/*.rbs")].each do |path|
  _, _, decls = RBS::Parser.parse_signature(File.read(path))
  walk = lambda do |d, ns|
    next unless d.is_a?(RBS::AST::Declarations::Class) || d.is_a?(RBS::AST::Declarations::Module)
    name = d.name.with_prefix(ns).to_s
    name = "::#{name}" unless name.start_with?("::")
    d.members.each do |m|
      case m
      when RBS::AST::Members::MethodDefinition
        declared[name][m.kind == :singleton ? :singleton : :instance] << m.name.to_s
        declared[name][:singleton] << m.name.to_s if m.kind == :singleton_instance
      when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module then walk.(m, d.name.with_prefix(ns).to_namespace)
      end
    end
    models << name.delete_suffix("::ActiveRecord_Relation") if name.end_with?("::ActiveRecord_Relation")
  end
  decls.each { walk.(_1, RBS::Namespace.empty) }
end
out = +"# Prototype: the spawn axiom (see verification/research/rails_axioms).\n"
added = 0
models.uniq.sort.each do |m|
  rel = "#{m}::ActiveRecord_Relation"
  [[m, :singleton], [rel, :instance], ["#{m}::ActiveRecord_Associations_CollectionProxy", :instance]].each do |owner, kind|
    next unless declared.key?(owner)
    have = declared[owner][kind]
    lines = SPAWN.reject { have.include?(_1) || (kind == :singleton && NOT_ON_CLASS.include?(_1)) }.map do |name, type|
      t = format(type, r: rel, m: m)
      "  def #{kind == :singleton ? "self." : ""}#{name}: #{t}"
    end
    next if lines.empty?
    added += lines.size
    out << "class #{owner}\n#{lines.join("\n")}\nend\n"
  end
end
File.write(File.join(root, "sig/r5_spawn.rbs"), out)
warn "models #{models.uniq.size}, members #{added}"

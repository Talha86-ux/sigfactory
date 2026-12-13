# frozen_string_literal: true

# Identify one Rails idiom in the authenticated query source. A guard
# after other statements may be conditional, so leave it unresolved.
require_relative "../dependencies/inventory"
require "json"

module QueryBodies
  PATH = "lib/active_record/relation/query_methods.rb"

  def self.definitions(source)
    tree = Prism.parse(source)
    raise unless tree.success?
    defs = []
    tree.value.breadth_first_search do |node|
      defs << node if node.is_a?(Prism::DefNode) && !node.receiver
      false
    end
    defs.group_by { _1.name.to_s }
  end

  def self.helper?(node)
    branch = node.body&.body&.first
    return false unless branch.is_a?(Prism::IfNode) && branch.predicate.slice == "args.blank?"
    return false unless node.parameters.requireds.map(&:name) == %i[method_name args]

    call = branch.statements.body.first
    call.is_a?(Prism::CallNode) && !call.receiver && call.name == :raise &&
      call.arguments.arguments.first.slice == "ArgumentError"
  end

  def self.extract(node, defs)
    params = node.parameters
    return unless params&.rest.is_a?(Prism::RestParameterNode) && params.slice == "*#{params.rest.name}"
    return unless node.body.is_a?(Prism::StatementsNode)
    first, *others = node.body.body
    return unless first.is_a?(Prism::CallNode) && !first.receiver && first.name == :check_if_method_has_arguments!
    return unless first.arguments&.arguments&.map(&:slice) == ["__callee__", params.rest.name.to_s]
    last = others.last
    return unless last.is_a?(Prism::CallNode) && last.receiver&.slice == "spawn" && last.name == :"#{node.name}!"
    return unless last.arguments&.slice == params.slice && !last.block
    bangs = defs.fetch(last.name.to_s, [])
    return unless bangs.one?
    bang = bangs.first
    return unless bang.body.is_a?(Prism::StatementsNode) && bang.body.body.last.is_a?(Prism::SelfNode)
    return if [node, bang].any? { |body| body.breadth_first_search { _1.is_a?(Prism::ReturnNode) } }

    { guard: first.location.start_line, spawn_call: last.location.start_line,
      bang: bang.name, bang_line: bang.location.start_line, self_line: bang.body.body.last.location.start_line }
  end

  def self.run(root, cache)
    trace = JSON.parse(File.read("#{root}/dynamic_trace.json"))
    gem = JSON.parse(File.read("#{root}/source.json")).fetch("gems").find { _1["name"] == "activerecord" }
    file = File.join(cache, "#{gem.fetch('id')}.gem")
    raise unless Digest::SHA256.file(file).hexdigest == gem.fetch("sha256")
    source = nil
    Inventory.sources(file) { |path, entry| source = entry.read if path == PATH }
    digest = Digest::SHA256.hexdigest(source)
    defs = definitions(source)
    helpers = defs.fetch("check_if_method_has_arguments!")
    raise "Unknown guard" unless helpers.one? && helper?(helpers.first)
    rows = trace.fetch("rows").filter_map do |row|
      target = row["target"]
      next unless target && target["owner"] == "ActiveRecord::QueryMethods" && target.dig("site", "path") == PATH
      raise unless target.dig("site", "sha256") == digest
      matches = defs.fetch(target.fetch("original"), []).select { _1.location.start_line == target.dig("site", "line") }
      next unless matches.one?
      evidence = extract(matches.first, defs) or next
      row.slice("key", "via", "target", "wrapper").merge(evidence).merge(helper: helpers.first.location.start_line)
    end
    warn "Matched #{rows.size} guarded spawn calls."
    File.write("#{root}/query_bodies.json", JSON.pretty_generate({ lock: JSON.parse(File.read("#{root}/runtime.json")).fetch("lock"), rows: }))
  end
end

QueryBodies.run(*ARGV) if $PROGRAM_NAME == __FILE__

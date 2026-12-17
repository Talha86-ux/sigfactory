# frozen_string_literal: true

# Carry a settled class result to a generated relation method. The
# forwarding contract supplies the link. An equal name is not a link.
module OwnResults
  module ForwardedResults
    module_function

    SHAPE = "() ?{ (?) -> untyped }"
    RELATION = "::ActiveRecord_Relation"

    # The class and the relation start with different scopes. Only use
    # a single order call whose declared result is the concrete relation.
    def order_call(app, facts, key, calls, relation)
      owner, name = key.split(".")
      tree = Prism.parse_file(File.join(app, facts.path))
      return false unless tree.success?

      queue = [tree.value]
      until queue.empty?
        node = queue.pop
        queue.concat(node.compact_child_nodes)
        next unless node.is_a?(Prism::DefNode) && node.name.to_s == name && node.receiver.is_a?(Prism::SelfNode)
        next if node.parameters || !node.body.is_a?(Prism::StatementsNode) || !node.body.body.one?

        value = node.body.body.first
        next unless value.is_a?(Prism::CallNode) && value.name == :order && !value.receiver && !value.block
        next unless value.arguments&.arguments&.one? && value.arguments.arguments.first.is_a?(Prism::StringNode)

        loc = value.location
        next unless facts.last == [loc.start_line, loc.start_character_column]

        matches = calls.select do |path, call|
          path == facts.path && call["method_name"] == "order" &&
            call["start"].values_at("line", "column") == facts.last &&
            call["end"].values_at("line", "column") == [loc.end_line, loc.end_character_column]
        end
        return false unless matches.one?

        call = matches.first.last
        return call["kind"] == "typed" && call["self_type"] == "singleton(#{owner})" &&
               call["receiver_type"] == "self" && call["method_decls"] == ["#{owner}.order"] &&
               call["return_type"] == relation
      end
      false
    end

    # Only try this after the last round. A withdrawn class result then
    # leaves no copy, and no forwarded result can justify its own input.
    def apply(app, work, source, typed, before, lines)
      additions = declarations(app, source, typed, before)
      return unless additions.any?

      file = File.join(app, "sig/own_results/results.rbs")
      original = File.read(file)
      File.write(file, original + additions.join)
      regenerate(app)
      after = OwnResults.scarp(app, File.join(work, "forwarded.json"), calls: true)
      checked = OwnResults.check_lines(app, File.join(work, "forwarded.jsonl"))
      return after if checked == lines && improves?(before, after)

      File.write(file, original)
      regenerate(app)
      nil
    end

    def regenerate(app)
      out, ok = OwnResults.sh(app, "bundle", "exec", "sigfactory", "rbs")
      raise "sigfactory rbs failed: #{out}" unless ok
    end

    # A net gain can hide a lost call. Compare the same source sites,
    # including multiplicity, and keep every existing diagnostic.
    def improves?(before, after)
      return false unless diagnostics(before) == diagnostics(after)

      first = calls_by_site(before)
      last = calls_by_site(after)
      return false unless first.keys.to_set == last.keys.to_set

      first.all? do |site, kinds|
        current = last.fetch(site)
        current.size == kinds.size && current.count("typed") >= kinds.count("typed")
      end && OwnResults.untyped_calls(after) < OwnResults.untyped_calls(before)
    end

    def calls_by_site(document)
      sites = Hash.new { |h, key| h[key] = [] }
      document.fetch("files").each do |file|
        Array(file["calls"]).each do |call|
          sites[[file["path"], call["start"], call["end"], call["method_name"]]] << call["kind"]
        end
      end
      sites
    end

    def diagnostics(document)
      document.fetch("files").flat_map do |file|
        file.fetch("diagnostics").map { |row| [file["path"], row] }
      end.tally
    end

    def declarations(app, source, typed, document)
      methods, = OwnResults.skeleton(app)
      calls = document.fetch("files").flat_map { |file| Array(file["calls"]).map { |call| [file["path"], call] } }
      lines = Hash.new { |h, key| h[key] = [] }
      Dir.glob("sig/sigfactory/**/*.rbs", base: app).each do |file|
        owner = nil
        File.foreach(File.join(app, file)) do |line|
          owner = line.split[1] if line.start_with?("class ", "module ")
          owner = nil if line.start_with?("end")
          next unless owner&.end_with?(RELATION)

          match = line.match(/\A  %a\{forwards_to: (\S+)\} def (\w+[?!]?): /) or next
          lines[[owner, match[2]]] << line
        end
      end
      lines.filter_map do |(relation, name), rows|
        owner = relation.delete_suffix(RELATION)
        key = "#{owner}.#{name}"
        target = "#{relation}##{name}"
        next unless typed[key] == ["  def self.#{name}: #{SHAPE}", relation]
        next unless rows == ["  %a{forwards_to: #{key}} def #{name}: #{SHAPE} -> untyped\n"]
        next if methods.key?(target) || source.defs.key?(target) || source.defs.key?("#{owner}.order")

        facts = source.defs[key]
        next unless facts && facts != :twice && facts.returns.zero?
        next unless order_call(app, facts, key, calls, relation)

        uses = calls.map(&:last).select { |c| Array(c["method_decls"]).include?(target) }
        next if uses.empty? || !uses.all? { |c| c["kind"] == "typed" && c["method_decls"] == [target] && c["receiver_type"] == relation }

        "class #{relation}\n#{rows.first.sub(/untyped\n\z/, "#{relation}\n")}end\n"
      end
    end
  end
end

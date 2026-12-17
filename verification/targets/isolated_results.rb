# frozen_string_literal: true

# A marker on an argument can hide a result when all bodies are probed
# together. Retry one direct update in a copy after the rounds settle.
# No result of this pass feeds the next probe.
require "tmpdir"
require_relative "diagnostic_counts"

module OwnResults
  module IsolatedResults
    module_function

    # Read every alternative. The order of overloads must not decide
    # the result, even if the checker picked one for an untyped value.
    def always_true?(app, line)
      return false unless line&.overloaded

      lines = File.readlines(File.join(app, line.file))
      alternatives = lines.drop(line.index + 1).take_while { _1.match?(/\A\s+\|/) }
      types = [line.text.split("update!:", 2).last, *alternatives.map { _1.sub(/\A\s+\|/, "") }]
      types.all? do |text|
        RBS::Parser.parse_method_type(text.strip, require_eof: true).type.return_type.to_s == "true"
      end
    rescue RBS::ParsingError
      false
    end

    def candidates(app, source, methods, batch, normal)
      files = normal.fetch("files").to_h { [_1["path"], Array(_1["calls"])] }
      batch.fetch("files").flat_map do |file|
        path = file.fetch("path")
        file.fetch("diagnostics").filter_map do |error|
          next unless error["code"] == "Ruby::UnresolvedOverloading"
          context = error["context"] or next
          owner = context["class_name"]
          next unless owner && owner == context["self_type"]

          key = "#{owner}##{context["method_name"]}"
          facts = source.defs[key]
          line = methods[key]
          next unless facts && facts != :twice && facts.path == path && facts.returns.zero?
          next unless line && !line.overloaded && line.text.end_with?(" -> untyped\n")
          next unless facts.last_node == :call_node && facts.last == error["start"].values_at("line", "column")

          matches = files.fetch(path, []).select { _1["start"] == error["start"] && _1["end"] == error["end"] }
          next unless matches.one?
          call = matches.first
          next unless call["kind"] == "typed" && call["self_type"] == owner && call["receiver_type"] == "self"
          next unless call["method_name"] == "update!" && call["method_decls"] == ["#{owner}#update!"]
          next unless call["return_type"] == "true" && always_true?(app, methods["#{owner}#update!"])

          tree = Prism.parse_file(File.join(app, path))
          next unless tree.success?
          # A sole call leaves no other branch or rescue result to account for.
          node = tree.value.statements.body.grep(Prism::ClassNode).filter_map do |klass|
            next unless klass.constant_path.is_a?(Prism::ConstantReadNode) && "::#{klass.constant_path.name}" == owner
            next unless klass.body.is_a?(Prism::StatementsNode)
            klass.body.body.grep(Prism::DefNode).find { _1.name.to_s == context["method_name"] && !_1.receiver }
          end.first
          next unless node && !node.parameters && node.body.is_a?(Prism::StatementsNode) && node.body.body.one?
          value = node.body.body.first
          next unless value.is_a?(Prism::CallNode) && value.name == :update! && !value.receiver && !value.block
          next unless [value.location.end_line, value.location.end_character_column] == error["end"].values_at("line", "column")

          [key, line, path, context, node.name_loc, call]
        end
      end
    end

    # A different expected type can change how the checker reads a
    # keyword value. Compare the whole expression, including its calls.
    def expression(document, path, site)
      file = document.fetch("files").find { _1["path"] == path }
      Array(file&.fetch("calls", nil)).select do |call|
        call["start"]["line"].between?(site["start"]["line"], site["end"]["line"])
      end
    end

    def diagnostics(document)
      DiagnosticCounts.of(document)
    end

    def confirmed?(normal, single, path, context, name)
      rows = diagnostics(single)
      marker = "sig/own_results/_probe.rbs"
      rows.delete(marker) if rows[marker] == {}
      expected = "Cannot allow method body have type `true` because declared as type `#{PROBE}`"
      removed = rows.fetch(path).keys.select do |row|
        row["context"] == context && row["code"] == "Ruby::MethodBodyTypeMismatch" &&
          row["header"] == expected && row["start"].values_at("line", "column") == [name.start_line, name.start_character_column]
      end
      return false unless removed.one? && rows[path].delete(removed.first) == 1
      rows == diagnostics(normal)
    end

    def apply(app, work, source, typed, ivars, number)
      require_relative "generated_diagnostics"

      methods, headers = OwnResults.skeleton(app)
      batch = JSON.parse(File.read("#{work}/probe-#{number}.json"))
      normal = OwnResults.scarp(app, "#{work}/normal.json", calls: true)
      found = candidates(app, source, methods, batch, normal)
      return unless found.one?
      key, line, path, context, name, site = found.first
      return if typed.key?(key)

      Dir.mktmpdir("single", work) do |dir|
        trial = File.join(dir, "app")
        FileUtils.cp_r(app, trial)
        file = File.join(trial, line.file)
        lines = File.readlines(file)
        prefix = line.text.delete_suffix(" -> untyped\n")
        lines[line.index] = "#{prefix} -> #{PROBE}\n"
        File.write(file, lines.join)
        marker = File.join(trial, "sig/own_results/_probe.rbs")
        File.write(marker, "class #{PROBE}\nend\n")
        single = OwnResults.scarp(trial, "#{work}/single.json", calls: true)
        next unless confirmed?(normal, single, path, context, name)

        calls = expression(normal, path, site)
        next unless calls == expression(single, path, site)

        File.delete(marker)
        FileUtils.cp(File.join(app, line.file), file)
        result = typed.merge(key => [prefix, "true"])
        OwnResults.write_own(trial, source.kinds, headers, result, ivars)
        regenerate(trial)
        checked = OwnResults.scarp(trial, "#{work}/trial.json", calls: true)
        next unless calls == expression(checked, path, site)
        next unless diagnostics(normal) == diagnostics(checked)
        before = OwnResults.check_lines(app, "#{work}/normal.jsonl")
        after = OwnResults.check_lines(trial, "#{work}/trial.jsonl")
        next unless GeneratedDiagnostics.same?(app, before, trial, after)

        typed.replace(result)
        OwnResults.write_own(app, source.kinds, headers, typed, ivars)
        regenerate(app)
      end
    end

    def regenerate(app)
      out, ok = OwnResults.sh(app, "bundle", "exec", "sigfactory", "rbs")
      raise "sigfactory rbs failed: #{out}" unless ok
    end
  end
end

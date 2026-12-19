# frozen_string_literal: true

# Experiment runner for Core Ruby translation and instance-variable checking.
#
# Responsibility:
#   --havoc-nodes    List all Prism::Node subclasses mapped conservatively to Havoc.
#   --shop           Measure how many instance variables typed in test/fixture/shop
#                    keep their type under the Core Ruby translator.
#   --cases FILE...  Evaluate external counterexample case files (ivar-set 2/3-tuples
#                    and own-ivar-set 5-tuples) and grade against runtime truth
#                    without embedding unpublished counterexample bodies in the repo.
#
# Boundary: --cases runs each case in an isolated child ruby process to observe
# runtime truth; --shop and --havoc-nodes are read-only static analyses.

require "optparse"
require "open3"
require "rbconfig"
require_relative "translator"
require_relative "ivar_checker"
require_relative "../../lib/sigfactory/assigned"

module Sigfactory
  module Semantics
    module Experiment
      def self.run_havoc_nodes
        all = Translator.all_prism_node_classes
        unhandled = Translator.unhandled_node_classes
        puts "Prism::Node subclasses: #{all.size} total, #{all.size - unhandled.size} handled, #{unhandled.size} havoc"
        unhandled.each { |klass| puts "  #{klass.name}" }
      end

      def self.run_shop(root = File.expand_path("../../test/fixture/shop", __dir__))
        files = Dir.glob(File.join(root, "app/**/*.rb")).sort.to_h do |abs|
          [abs.delete_prefix("#{root}/"), File.read(abs, encoding: "UTF-8")]
        end

        product_vars = Sigfactory::Assigned.variables(files, [])
        translator = Translator.new

        havocs_by_file = {}
        files.each do |rel, text|
          prog = translator.translate(text)
          havocs_by_file[rel] = prog.havocs unless prog.havocs.empty?
        end

        kept = 0
        dropped = []
        product_vars.each do |var|
          class_files = files.select { |_rel, text| text.include?("class #{var.owner.split('::').last}") }.keys
          file_havocs = class_files.flat_map { |f| havocs_by_file.fetch(f, []) }
          if file_havocs.empty?
            kept += 1
          else
            dropped << [var.owner, var.name, file_havocs.map(&:reason).uniq]
          end
        end

        puts "Shop app/**/*.rb files: #{files.size} total, #{havocs_by_file.size} with havoc"
        puts "Product written ivars: #{product_vars.size} total, #{kept} kept (#{product_vars.empty? ? 100.0 : (kept * 100.0 / product_vars.size).round(1)}%), #{dropped.size} dropped by havoc"
        dropped.each do |owner, name, reasons|
          puts "  DROPPED #{owner} #{name}: #{reasons.join(', ')}"
        end
      end

      # Build [id, source, runtime_probe] for one case entry, matching the
      # harnesses in ivar-set/rt.rb, ivar-set/rt_all.rb, and own-ivar-set/rt.rb.
      def self.build_case(path, entry)
        id = entry[0]
        base = File.basename(path)

        if path.include?("own-ivar-set") || entry.size >= 4
          src = entry[1].to_s
          expr = entry[2].to_s
          full = "#{src}\n#{expr}"
          probe = <<~RUBY
            #{src}
            v = (#{expr})
            puts v.is_a?(String) ? "STRING" : (v.is_a?(Integer) ? "INT" : "OTHER:\#{v.class}")
          RUBY
          return [id, full, probe]
        end

        if base.start_with?("r_")
          defs = entry[1].to_s
          expr = entry[2].to_s
          source = <<~RUBY
            class Box
              def initialize = @x = 1
              def v = @x
              def size = 1
            end
            #{defs}
            class Other
              def poke(box, which)
                #{expr}
              end
            end
          RUBY
        else
          call = entry[1].to_s
          extra = entry[2].to_s
          bad_def = base == "cases.rb" ? '  def bad = eval("@x = \'s\'")' : ""
          source = <<~RUBY
            class Box
              def initialize = @x = 1
              def v = @x
              def size = 1
            #{bad_def}
            end
            #{extra}
            class Other
              def poke(box, which)
                #{call}
              end
            end
          RUBY
        end

        probe = <<~RUBY
          #{source}
          b = Box.new
          Other.new.poke(b, :x)
          v = (#{id.to_s == "H22" ? "Box.new.v" : "b.v"})
          puts v.is_a?(String) ? "STRING" : (v.is_a?(Integer) ? "INT" : "OTHER:\#{v.class}")
        RUBY
        [id, source, probe]
      end

      def self.observe_runtime(probe)
        stdout, _stderr, status = Open3.capture3(RbConfig.ruby, "-e", probe)
        return :error unless status.success?

        case stdout.lines.last&.strip
        when "STRING" then :string
        when "INT" then :int
        else :other
        end
      end

      def self.run_cases(paths, cross_check_lean: false)
        checker = IvarChecker.new
        translator = Translator.new
        total = 0
        rt_string = 0
        caught_string = 0
        missed_ids = []
        rt_int = 0
        lost_int = 0
        lost_int_ids = []
        rt_other = 0
        lean_plans = {}
        ruby_verdicts = {}

        paths.each do |path|
          mod = Module.new
          mod.module_eval(File.read(path, encoding: "UTF-8"), path)
          cases = mod.const_get(:CASES)
          puts "=== #{path} (#{cases.size} cases) ==="
          cases.each do |entry|
            id, source, probe = build_case(path, entry)
            total += 1
            truth = observe_runtime(probe)

            program = translator.translate(source)
            results = checker.check_program(program)
            if cross_check_lean
              plan_key = "#{path}::#{id}"
              lean_plans[plan_key] = checker.build_plan(program)
              ruby_verdicts[plan_key] = results.transform_values(&:types)
            end
            res = results[["Box", "@x"]]
            kept_int = !res.nil? && !res.untyped? && res.types == [:int]
            verdict = if res.nil? || res.untyped?
                        "REFUSED(#{res ? res.havocs.map(&:reason).uniq.join(',') : 'no_result'})"
                      elsif kept_int
                        "KEPT(::Integer)"
                      else
                        "WIDENED(#{res.types.join('|')})"
                      end

            case truth
            when :string
              rt_string += 1
              if kept_int
                missed_ids << id
              else
                caught_string += 1
              end
            when :int
              rt_int += 1
              unless kept_int
                lost_int += 1
                lost_int_ids << id
              end
            else
              rt_other += 1
            end

            puts "  #{id}: rt=#{truth} checker=#{verdict}"
          end
        end

        puts "=== Summary ==="
        puts "Total cases: #{total} (rt_string=#{rt_string}, rt_int=#{rt_int}, rt_other/error=#{rt_other})"
        puts "Counterexamples caught (not typed ::Integer): #{caught_string}/#{rt_string}"
        puts "Missed counterexample IDs: #{missed_ids.empty? ? '(none)' : missed_ids.join(', ')}"
        puts "Controls lost (rt_int but not typed ::Integer): #{lost_int}/#{rt_int}"
        puts "Lost control IDs: #{lost_int_ids.empty? ? '(none)' : lost_int_ids.join(', ')}"

        if cross_check_lean
          lean_results = IvarChecker.run_lean_batch(lean_plans)
          mismatches = []
          ruby_verdicts.each do |key, rb_map|
            lean_map = lean_results.fetch(key, {})
            if rb_map != lean_map
              mismatches << [key, rb_map, lean_map]
            end
          end
          puts "Lean cross-check: #{ruby_verdicts.size - mismatches.size}/#{ruby_verdicts.size} exact match (#{mismatches.size} mismatches)"
          mismatches.each { |k, r, l| puts "  MISMATCH #{k}: ruby=#{r.inspect} lean=#{l.inspect}" }
          exit 1 unless mismatches.empty?
        end
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  mode = nil
  cross_check_lean = false
  OptionParser.new do |opts|
    opts.on("--havoc-nodes", "List Prism::Node subclasses mapped to havoc") { mode = :havoc_nodes }
    opts.on("--shop", "Run shop retention experiment") { mode = :shop }
    opts.on("--cases", "Run counterexample case files") { mode = :cases }
    opts.on("--lean", "Cross-check every case against Lean CoreRubyCheck") { cross_check_lean = true }
  end.parse!(ARGV)

  case mode
  when :havoc_nodes then Sigfactory::Semantics::Experiment.run_havoc_nodes
  when :shop then Sigfactory::Semantics::Experiment.run_shop
  when :cases then Sigfactory::Semantics::Experiment.run_cases(ARGV, cross_check_lean: cross_check_lean)
  else
    warn "Usage: ruby verification/semantics/experiment.rb [--havoc-nodes | --shop | --cases [--lean] FILE...]"
    exit 1
  end
end

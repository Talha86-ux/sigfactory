# frozen_string_literal: true

# Experiment runner for Core Ruby translation and instance-variable checking.
#
# Responsibility:
#   --havoc-nodes    List all Prism::Node subclasses mapped conservatively to Havoc.
#   --shop           Measure how many instance variables typed in test/fixture/shop
#                    keep their type under the Core Ruby translator.
#   --cases FILE...  Evaluate external counterexample case files (CASES = [[id, expr, extra?], ...])
#                    without embedding unpublished counterexample bodies in the repository.
#
# Boundary: read-only analysis; does not execute target Ruby code or modify lib/.

require "optparse"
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
          # Find the file(s) defining this class.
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
        havocs_by_file.each do |rel, hs|
          puts "  FILE #{rel}: #{hs.map(&:reason).uniq.join(', ')}"
        end
      end

      def self.run_cases(paths)
        checker = IvarChecker.new
        total = 0
        refused = 0
        widened = 0
        kept_int = 0

        paths.each do |path|
          mod = Module.new
          mod.module_eval(File.read(path, encoding: "UTF-8"), path)
          cases = mod.const_get(:CASES)
          puts "=== #{path} (#{cases.size} cases) ==="
          cases.each do |entry|
            id, expr, extra = entry
            total += 1
            source = <<~RUBY
              class Box
                def initialize
                  @x = 1
                end
                def x
                  @x
                end
              end
              #{extra}
              #{expr}
            RUBY
            results = checker.check_source(source)
            res = results[["Box", "@x"]]
            if res.nil? || res.untyped?
              refused += 1
              reasons = res ? res.havocs.map(&:reason).uniq.join(",") : "no_result"
              puts "  #{id}: REFUSED (#{reasons})"
            elsif res.types == [:int]
              kept_int += 1
              puts "  #{id}: KEPT ::Integer"
            else
              widened += 1
              puts "  #{id}: WIDENED (#{res.types.join(' | ')})"
            end
          end
        end

        puts "Summary: total=#{total}, refused(havoc)=#{refused}, widened=#{widened}, kept_int=#{kept_int}"
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  mode = nil
  case_files = []
  OptionParser.new do |opts|
    opts.on("--havoc-nodes", "List Prism::Node subclasses mapped to havoc") { mode = :havoc_nodes }
    opts.on("--shop", "Run shop retention experiment") { mode = :shop }
    opts.on("--cases", "Run counterexample case files") { mode = :cases }
  end.parse!(ARGV)
  case_files = ARGV

  case mode
  when :havoc_nodes then Sigfactory::Semantics::Experiment.run_havoc_nodes
  when :shop then Sigfactory::Semantics::Experiment.run_shop
  when :cases then Sigfactory::Semantics::Experiment.run_cases(case_files)
  else
    warn "Usage: ruby verification/semantics/experiment.rb [--havoc-nodes | --shop | --cases FILE...]"
    exit 1
  end
end

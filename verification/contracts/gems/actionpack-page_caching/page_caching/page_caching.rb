# frozen_string_literal: true

# Give a controller the page cache calls observed on the locked gems.
# The directory can be a callable and the cache can be off, so this rule
# describes the arguments alone. It never reads a cache or writes a page.

require_relative "../../../contract"

module Contracts
  class PageCaching < Contract
    about "The page cache adds a directory reader to controllers and a class method to cache a page."
    after "strong_parameters"

    stands_on "actionpack", "lib/action_controller/base.rb" => []
    stands_on "actionpack-page_caching", "lib/action_controller/page_caching.rb" => [],
      "lib/action_controller/caching/pages.rb" => []
    derives "the public class and instance methods and their positional parameters from the locked controller after loading the page cache"
    at_run_time "ActionController::Base.page_cache_directory and perform_caching",
      free: "they can change the result but not which arguments the methods take"
    observed_by "page_caching_conformance", on: :archives
    assumes "the application loads the page cache extension on ActionController::Base and does not replace its methods"

    CALLS = {
      "cache_page" => [:singleton, :cache_page, %w[req req opt opt]],
      "directory" => [:singleton, :page_cache_directory, []],
      "reader" => [:instance, :page_cache_directory, []]
    }.freeze

    def self.write(page)
      page.stop("no verified controller ancestry") unless page.wrote("strong_parameters")
      shapes = page.observed.fetch("parameters")
      page.stop("the page cache takes other arguments") unless shapes == CALLS.transform_values(&:last)

      page.add(<<~RBS)
        class ::ActionController::Base
          def self.cache_page: (untyped, untyped, ?untyped, ?untyped) -> untyped
          def self.page_cache_directory: () -> untyped
          def page_cache_directory: () -> untyped
        end
      RBS
    end

    def self.examples(probe, _report)
      probe.accepts 'ActionController::Base.cache_page("order", "/order", nil, false)', as: "untyped"
      probe.accepts "ActionController::Base.page_cache_directory", as: "untyped"
      probe.accepts "order.page_cache_directory", order: "::ActionController::Base", as: "untyped"
      probe.refuses 'ActionController::Base.cache_page("order")', as: "untyped", because: "Ruby::InsufficientPositionalArguments"
      probe.refuses "order.page_cache_directory(1)", order: "::ActionController::Base", as: "untyped", because: "Ruby::UnexpectedPositionalArgument"
    end

    # Refuse any RBS shape outside the positional language of the proof.
    def self.certify(lean, report, signatures)
      CALLS.each do |key, (kind, name, _)|
        seen = report.fetch("observations").fetch("parameters").fetch(key)
        raise "Not a positional method" unless seen == ["req"] * seen.count("req") + ["opt"] * seen.count("opt")

        methods = signatures.methods("ActionController::Base", name, kind: kind)
        written = methods.flat_map(&:overloads).map do |arm|
          method = arm.method_type
          fn = method.type
          unless method.type_params.empty? && !method.block && fn.is_a?(RBS::Types::Function) &&
              !fn.has_keyword? && !fn.rest_positionals && fn.trailing_positionals.empty? &&
              fn.each_type.all? { _1.is_a?(RBS::Types::Bases::Any) }
            raise "Unexpected page cache signature"
          end
          lean.tuple(fn.required_positionals.size, fn.optional_positionals.size)
        end
        lean.decide "accepts", seen.count("req"), seen.size, lean.list(written), about: key
      end
    end
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "candidates"
require_relative "candidate_conformance"

# An invented library: a sheet of paper that folds.
module Paper
  class Crease; end

  module Folding
    def crease = (@crease ||= Crease.new)
    def last_crease = @last_crease
    def unfold(times = 1) = Array.new(times) { Crease.new }.last
    def label = "plain"
    private def hidden_crease = Crease.new
  end

  class Sheet
    include Folding
  end

  # Answers crease with a definition of its own.
  class Card < Sheet
    def crease = nil
  end

  class Envelope
    def initialize(flap) = @flap = flap
    def seal = Crease.new
  end
end

class CandidatesTest < Minitest::Test
  CANDIDATES = <<~RBS
    module Paper
      module Folding
        def crease: () -> Crease
        def last_crease: () -> Crease
        def unfold: () -> Crease
        def label: () -> Crease
        def hidden_crease: () -> Crease
        def tear: () -> Crease
        def each_crease: () { (Crease) -> void } -> Crease
        def self.fold: () -> Crease
        def creases: () -> Array[Crease]
      end
      class Envelope
        def seal: () -> Crease
      end
    end
  RBS

  UNTYPED = PortableApplication::UNTYPED

  SIGNATURE = <<~RBS
    module ::Paper
    end
    class ::Paper::Sheet
      def crease: #{UNTYPED}
      def label: #{UNTYPED}
    end
    class ::Paper::Card < ::Paper::Sheet
    end
  RBS

  # A run as the pipeline makes it: the plan and what the conformance printed,
  # each through its file.
  def rendered(signature, *texts)
    Dir.mktmpdir do |dir|
      texts.each_with_index { |text, index| File.write("#{dir}/hints#{index}.rbs", text) }
      plan = JSON.parse(JSON.generate(Candidates.plan(texts.each_index.map { "#{dir}/hints#{_1}.rbs" })))
      File.write("#{dir}/#{Candidates::PLAN}", JSON.generate(plan))
      File.write("#{dir}/#{Candidates::OBSERVATIONS}", JSON.generate(candidates: CandidateConformance.run(plan)))
      Candidates.render(signature, dir)
    end
  end

  def record(report, name) = report.fetch(:records).find { _1.fetch("name") == name }

  def method_types(signature, klass, name)
    loader = RBS::EnvironmentLoader.new
    environment = RBS::Environment.from_loader(loader)
    buffer = RBS::Buffer.new(name: "candidates.rbs", content: signature)
    _, directives, decls = RBS::Parser.parse_signature(buffer)
    environment.add_source(RBS::Source::RBS.new(buffer, directives, decls))
    builder = RBS::DefinitionBuilder.new(env: environment.resolve_type_names)
    builder.build_instance(RBS::TypeName.parse(klass)).methods.fetch(name).method_types.map(&:to_s)
  end

  def test_a_candidate_that_held_takes_the_place_of_the_untyped_declaration
    text, report = rendered(SIGNATURE, CANDIDATES)
    crease = record(report, "crease")
    assert_equal "observed", crease.fetch("result")
    assert_equal ["Paper::Sheet"], crease.fetch("written")
    assert_equal({ "Paper::Crease" => 4 }, crease.fetch("classes"))
    assert_equal "Paper::Folding", crease.fetch("defined_in")
    assert_equal ["() ?{ (*untyped, **untyped) -> untyped } -> ::Paper::Crease"], method_types(text, "::Paper::Sheet", :crease)
    assert_equal 1, report.fetch(:written)
    assert_equal 64, report.fetch(:sources).first.fetch("sha256").size
  end

  def test_a_class_below_with_its_own_definition_stays_untyped
    text, = rendered(SIGNATURE, CANDIDATES)
    assert_equal [RBS::Parser.parse_method_type(UNTYPED).to_s], method_types(text, "::Paper::Card", :crease)
  end

  def test_the_return_class_is_declared_where_nothing_declares_it
    text, report = rendered(SIGNATURE, CANDIDATES)
    assert_includes text, "class ::Paper::Crease < ::Object\n"
    assert_includes report.fetch(:declared).keys, "Paper::Crease"
  end

  def test_a_wrong_candidate_is_dropped_and_the_declaration_stays
    text, report = rendered(SIGNATURE, CANDIDATES)
    label = record(report, "label")
    assert_equal %w[dropped contradicted], label.values_at("result", "reason")
    assert_equal "a call returned String", label.fetch("detail")
    assert_equal [RBS::Parser.parse_method_type(UNTYPED).to_s], method_types(text, "::Paper::Sheet", :label)
  end

  def test_nil_contradicts_a_candidate_that_does_not_say_nil
    _, report = rendered(SIGNATURE, CANDIDATES)
    assert_equal ["contradicted", "a call returned NilClass"], record(report, "last_crease").values_at("reason", "detail")
  end

  def test_a_candidate_that_says_nil_holds_and_is_written_as_it_is
    text, report = rendered(SIGNATURE, "module Paper\n  module Folding\n    def last_crease: () -> Crease?\n  end\nend\n")
    assert_equal "observed", record(report, "last_crease").fetch("result")
    assert_includes text, "class ::Paper::Sheet\n  def last_crease: () ?{ (*untyped, **untyped) -> untyped } -> ::Paper::Crease?\nend\n"
  end

  def test_each_other_candidate_is_dropped_with_its_reason
    _, report = rendered(SIGNATURE, CANDIDATES)
    reasons = report.fetch(:records).to_h { [_1.fetch("name"), [_1["reason"], _1["detail"]]] }
    assert_equal ["shape", "the method takes opt times"], reasons.fetch("unfold")
    assert_equal ["shape", "the method is private"], reasons.fetch("hidden_crease")
    assert_equal ["unreached", "the owner does not answer the method"], reasons.fetch("tear")
    assert_equal ["unsupported", "it takes a block"], reasons.fetch("each_crease")
    assert_equal ["unsupported", "it is not an instance method"], reasons.fetch("fold")
    assert_equal ["unsupported", "its return type is not one class"], reasons.fetch("creases")
    assert_equal ["unreached", "the conformance could not call it: ArgumentError"], reasons.fetch("seal")
    assert_equal({ "contradicted" => 2, "observed" => 1, "shape" => 2, "unreached" => 2, "unsupported" => 3 }, report.fetch(:summary))
  end

  def test_a_type_a_contract_wrote_stays
    signature = SIGNATURE.sub("def crease: #{UNTYPED}", "def crease: () -> ::Integer")
    text, report = rendered(signature, CANDIDATES)
    assert_equal signature, text
    assert_equal({ "Paper::Sheet" => "the signatures already type it" }, record(report, "crease").fetch("kept"))
    assert_equal 0, report.fetch(:written)
  end

  def test_a_name_is_looked_up_through_the_namespaces_as_written
    _, report = rendered(SIGNATURE, "module Paper::Folding\n  def crease: () -> Crease\nend\n")
    assert_equal ["unreached", "the return class is not loaded"], record(report, "crease").values_at("reason", "detail")
  end

  def test_two_declarations_of_one_method_are_both_dropped
    _, report = rendered(SIGNATURE, CANDIDATES, "module Paper\n  module Folding\n    def crease: () -> Crease?\n  end\nend\n")
    creases = report.fetch(:records).select { _1.fetch("name") == "crease" }
    assert_equal [["unsupported", "the files declare it more than once"]] * 2, creases.map { _1.values_at("reason", "detail") }
  end

  def test_a_file_that_does_not_parse_stops_no_other_file
    _, report = rendered(SIGNATURE, "class Paper::Torn\n  def", CANDIDATES)
    assert_equal ["RBS::ParsingError", nil], report.fetch(:sources).map { _1["unreadable"] }
    assert_equal "observed", record(report, "crease").fetch("result")
  end

  def test_no_plan_changes_nothing
    Dir.mktmpdir { |dir| assert_equal [SIGNATURE, { unresolved: "no candidates named" }], Candidates.render(SIGNATURE, dir) }
  end
end

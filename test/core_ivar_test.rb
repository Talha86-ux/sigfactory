# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "tempfile"
require_relative "../lib/sigfactory/core_ivar"

class CoreIvarTest < Minitest::Test
  def test_fails_closed_when_checker_env_missing
    prev = ENV["SIGFACTORY_CORE_CHECKER"]
    ENV.delete("SIGFACTORY_CORE_CHECKER")
    vars = [Sigfactory::Results::Variable.new(owner: "::Box", name: "@x", type: "::Integer", reason: nil)]
    gated = Sigfactory::CoreIvar.gate(vars, { "box.rb" => "class Box; def initialize; @x = 1; end; end" })
    assert_nil gated.first.type
    assert_match(/checker unavailable/, gated.first.reason)
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev
  end

  def test_fails_closed_when_checker_refuses_variable
    prev = ENV["SIGFACTORY_CORE_CHECKER"]
    Tempfile.create(["fake-checker", ".rb"]) do |f|
      f.write("#!/usr/bin/env ruby\nputs '{\"results\":[{\"klass\":\"Box\",\"ivar\":\"@x\",\"types\":null}]}'\n")
      f.close
      File.chmod(0o755, f.path)
      ENV["SIGFACTORY_CORE_CHECKER"] = f.path

      vars = [Sigfactory::Results::Variable.new(owner: "::Box", name: "@x", type: "::Integer", reason: nil)]
      gated = Sigfactory::CoreIvar.gate(vars, { "box.rb" => "class Box; def initialize; @x = 1; end; end" })
      assert_nil gated.first.type
      assert_match(/refused by Lean checker/, gated.first.reason)
    end
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev
  end

  def test_keeps_rounds_type_when_checker_accepts_the_same_type
    gated = with_checker(%w[str int]) { gate("::Integer | ::String") }
    assert_equal "::Integer | ::String", gated.type
    assert_nil gated.reason
  end

  def test_withdraws_when_checker_type_is_wider_than_rounds
    gated = with_checker(%w[int str]) { gate("::Integer") }
    assert_nil gated.type
    assert_match(/Lean type ::Integer \| ::String differs from rounds ::Integer/, gated.reason)
  end

  def test_withdraws_when_checker_type_differs_from_rounds
    gated = with_checker(%w[str]) { gate("::Integer") }
    assert_nil gated.type
    assert_match(/differs from rounds/, gated.reason)
  end

  def test_never_types_a_variable_the_rounds_left_untyped
    gated = with_checker(%w[int]) { gate(nil, reason: "read before write") }
    assert_nil gated.type
    assert_equal "read before write", gated.reason
  end

  def test_withdraws_on_unmapped_checker_type
    gated = with_checker(%w[proc]) { gate("::Integer") }
    assert_nil gated.type
    assert_match(/unmapped type/, gated.reason)
  end

  def test_refuse_all_keeps_the_reason_of_an_untyped_variable
    prev = ENV["SIGFACTORY_CORE_CHECKER"]
    ENV.delete("SIGFACTORY_CORE_CHECKER")
    gated = gate(nil, reason: "read before write")
    assert_equal "read before write", gated.reason
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev
  end

  def test_members_split_only_top_level_unions
    assert_equal ["::Array[::Integer | ::String]", "nil"],
      Sigfactory::CoreIvar.members("nil | ::Array[::Integer | ::String]")
  end

  def test_members_open_a_wrapping_pair_of_parentheses
    assert_equal ["::User", "nil"], Sigfactory::CoreIvar.members("(::User | nil)")
    assert_equal ["::Domain & ::Domain::_Unsaved"], Sigfactory::CoreIvar.members("(::Domain & ::Domain::_Unsaved)")
    assert_equal ["(::A | nil) -> ::B"], Sigfactory::CoreIvar.members("(::A | nil) -> ::B")
  end

  def test_nil_only_on_the_rounds_side_stands_and_only_on_the_checker_side_refuses
    assert Sigfactory::CoreIvar.same_members?("bool", "bool | nil")
    assert Sigfactory::CoreIvar.same_members?("(::User | nil)", "::User | nil")
    refute Sigfactory::CoreIvar.same_members?("::User | nil", "::User")
    refute Sigfactory::CoreIvar.same_members?("::User | ::Admin", "::User | nil")
  end

  def test_hypotheses_recorded_in_used_hypotheses_and_ledger_assumes
    prev_checker = ENV["SIGFACTORY_CORE_CHECKER"]
    prev_hyps = ENV["SIGFACTORY_CORE_HYPOTHESES"]
    ENV["SIGFACTORY_CORE_HYPOTHESES"] = "H_lib_ivar_frame, H_rails_generated"
    assert_equal %w[H_lib_ivar_frame H_rails_generated], Sigfactory::CoreIvar.hypotheses

    Tempfile.create(["fake-checker-hyps", ".rb"]) do |f|
      row = JSON.generate({
        "results" => [{
          "klass" => "Box",
          "ivar" => "@x",
          "types" => ["int"],
          "provenance" => { "hypotheses" => ["H_lib_ivar_frame"] }
        }]
      })
      f.write("#!/usr/bin/env ruby\nputs #{row.inspect}\n")
      f.close
      File.chmod(0o755, f.path)
      ENV["SIGFACTORY_CORE_CHECKER"] = f.path

      vars = [Sigfactory::Results::Variable.new(owner: "::Box", name: "@x", type: "::Integer", reason: nil)]
      used = {}
      out = Sigfactory::CoreIvar.gate(vars, { "box.rb" => "class Box; def initialize; @x = 1; end; end" }, used_hypotheses: used)
      assert_equal "::Integer", out.first.type
      assert_nil out.first.reason
      assert_equal ["hypothesis:H_lib_ivar_frame"], used["v:::Box@x"]

      require "sigfactory/ledger"
      decisions = Sigfactory::Results::Decisions.new(methods: [], variables: out, parameters: [])
      rows = Sigfactory::Ledger.rows(decisions: decisions, results: [], calls: [], assignments: [], texts: {}, hypotheses: used)
      vrow = rows.find { |r| r.id == "v:::Box@x" }
      assert_includes vrow.assumes, "hypothesis:H_lib_ivar_frame"
    end
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev_checker
    ENV["SIGFACTORY_CORE_HYPOTHESES"] = prev_hyps
  end

  # The gate hands the rounds' write-site types to the checker only under
  # H_checker_site, and keeps a named type the checker returns. The test job has
  # no Lean, so a stand-in checker answers with the site types it was handed;
  # verification/semantics/translator_test.rb runs the real one on the same case.
  def test_gate_hands_site_types_under_h_checker_site_and_records_it
    prev_checker = ENV["SIGFACTORY_CORE_CHECKER"]
    prev_hyps = ENV["SIGFACTORY_CORE_HYPOTHESES"]
    Tempfile.create(["fake-checker-sites", ".rb"]) do |f|
      f.write(<<~CHECKER)
        #!/usr/bin/env ruby
        require "json"
        payload = JSON.parse(File.read(ARGV[0]))
        sites = payload.fetch("site_types", {})
        types = sites.empty? ? nil : sites.values.uniq + ["nil"]
        hyps = payload.fetch("hypotheses", [])
        puts JSON.generate({ "results" => [{ "klass" => "DomainsController", "ivar" => "@domain", "types" => types, "provenance" => { "hypotheses" => hyps } }] })
      CHECKER
      f.close
      File.chmod(0o755, f.path)
      ENV["SIGFACTORY_CORE_CHECKER"] = f.path
      vars = [Sigfactory::Results::Variable.new(owner: "::DomainsController", name: "@domain", type: "::Domain | nil", reason: nil)]
      texts = { "app/controllers/domains_controller.rb" => "class DomainsController\n  def show\n    @domain = Domain.new\n  end\nend\n" }
      sites = { "app/controllers/domains_controller.rb:3:@domain" => "::Domain" }

      ENV["SIGFACTORY_CORE_HYPOTHESES"] = "H_lib_ivar_frame"
      without = Sigfactory::CoreIvar.gate(vars, texts, site_types: sites)
      assert_nil without.first.type

      ENV["SIGFACTORY_CORE_HYPOTHESES"] = "H_lib_ivar_frame,H_checker_site"
      used = {}
      out = Sigfactory::CoreIvar.gate(vars, texts, site_types: sites, used_hypotheses: used)
      assert_nil out.first.reason
      assert_equal "::Domain | nil", out.first.type
      assert_includes used["v:::DomainsController@domain"], "hypothesis:H_checker_site"

      require "sigfactory/ledger"
      decisions = Sigfactory::Results::Decisions.new(methods: [], variables: out, parameters: [])
      rows = Sigfactory::Ledger.rows(decisions: decisions, results: [], calls: [], assignments: [], texts: {}, hypotheses: used)
      vrow = rows.find { |r| r.id == "v:::DomainsController@domain" }
      assert_includes vrow.assumes, "hypothesis:H_checker_site"
    end
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev_checker
    ENV["SIGFACTORY_CORE_HYPOTHESES"] = prev_hyps
  end

  private

  def gate(type, reason: nil)
    vars = [Sigfactory::Results::Variable.new(owner: "::Box", name: "@x", type: type, reason: reason)]
    Sigfactory::CoreIvar.gate(vars, { "box.rb" => "class Box; def initialize; @x = 1; end; end" }).first
  end

  def with_checker(types)
    prev = ENV["SIGFACTORY_CORE_CHECKER"]
    Tempfile.create(["fake-checker", ".rb"]) do |f|
      row = JSON.generate({ "results" => [{ "klass" => "Box", "ivar" => "@x", "types" => types }] })
      f.write("#!/usr/bin/env ruby\nputs #{row.inspect}\n")
      f.close
      File.chmod(0o755, f.path)
      ENV["SIGFACTORY_CORE_CHECKER"] = f.path
      yield
    end
  ensure
    ENV["SIGFACTORY_CORE_CHECKER"] = prev
  end
end

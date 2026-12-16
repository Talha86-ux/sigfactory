# frozen_string_literal: true

# An invented shop checks the command boundary and the artifact. The
# tests control the exit code without running an application.
require "minitest/autorun"
require "tmpdir"
require_relative "full_check"

class FullCheckTest < Minitest::Test
  def shop(status, templates: true)
    Dir.mktmpdir do |dir|
      Dir.mkdir("#{dir}/config")
      Dir.mkdir("#{dir}/.sigfactory")
      File.write("#{dir}/config/sigfactory.rb", "Sigfactory.check_templates = #{templates}\n")
      File.write("#{dir}/bundle", <<~'SH')
        #!/bin/sh
        set -eu
        test "$SIGFACTORY_CHECKER" = scarp
        case "$3" in
          facts)
            grep -q "^Sigfactory.types_from_bodies = true" config/sigfactory.rb
            grep -q "^Sigfactory.check_templates = true" config/sigfactory.rb
            echo "{\"check_templates\":$TEMPLATES,\"types_from_bodies\":true}" > .sigfactory/facts.json ;;
          rbs) touch generated ;;
          check)
            test -f generated
            test "$*" = "exec sigfactory check --json --no-baseline --frozen"
            if test "$STATUS" = 1; then
              echo '{"path":"app/shop.rb","line":2,"column":3,"id":"Ruby::NoMethod","message":"missing price","finding_id":"a"}'
              echo '{"path":"app/shop.rb","line":4,"column":5,"id":"Ruby::NoMethod","message":"missing price","folded_into":"a"}'
            fi
            exit "$STATUS" ;;
          *) exit 2 ;;
        esac
      SH
      File.chmod(0o755, "#{dir}/bundle")
      path = "#{dir}/full_check.json"
      env = { "PATH" => "#{dir}:#{ENV.fetch("PATH")}", "TEMPLATES" => templates.to_s, "STATUS" => status.to_s }
      ok = system(env, RbConfig.ruby, File.join(__dir__, "full_check.rb"), dir, "shop", path, err: File::NULL)
      yield ok, File.exist?(path) && JSON.parse(File.read(path))
    end
  end

  def test_every_place_survives_grouping
    shop(1) do |ok, report|
      assert ok
      assert_equal [true, true, "scarp", "shop"], report.values_at("check_templates", "types_from_bodies", "checker", "target_commit")
      assert_equal [2, 4], report.fetch("diagnostics").map { _1.fetch("line") }
      assert_equal 1, report.dig("check", "lines")
    end
  end

  def test_only_a_clean_check_can_report_no_rows
    shop(0) { |ok, report| assert ok; assert_empty report.fetch("diagnostics") }
    shop(2) { |ok, report| refute ok; refute report }
    shop(0, templates: false) { |ok, report| refute ok; refute report }
  end
end

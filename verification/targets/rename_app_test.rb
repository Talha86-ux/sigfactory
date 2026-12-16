# frozen_string_literal: true

# Check the search tree without booting Rails. The shop has a template
# outside the check and a signature that the gem no longer writes.
require "minitest/autorun"
require "tmpdir"
require "fileutils"

class RenameAppTest < Minitest::Test
  def test_the_clone_keeps_the_template_and_uses_only_current_signatures
    Dir.mktmpdir do |dir|
      pin = "#{dir}/shop"
      app = "#{dir}/app"
      checked = "#{dir}/run/checked"
      FileUtils.mkdir_p(["#{pin}/sig", "#{pin}/app/views", "#{app}/config", "#{app}/sig"])
      FileUtils.touch(["#{pin}/sig/old.rbs", "#{pin}/app/views/order.html.erb"])
      %w[Gemfile Gemfile.lock Steepfile config/sigfactory.rb sig/order.rbs].each { FileUtils.touch("#{app}/#{_1}") }
      system("git", "init", "-q", pin, exception: true)
      system("git", "-C", pin, "add", ".", exception: true)
      system("git", "-C", pin, "-c", "user.name=Shop", "-c", "user.email=shop@localhost", "commit", "-qm", "Set up shop", exception: true)
      # Record the environment at the command boundary without booting Rails.
      File.write("#{dir}/bundle", <<~'SH')
        #!/bin/sh
        for command do :; done
        if [ "$4" = "--frozen" ]; then
          mkdir -p "$command"
          echo 'check "test", "spec"' > "$command/Steepfile"
        fi
        echo "$command ${SIGFACTORY_CHECKER:-default} ${SCARP_EXECUTABLE:-default}" >> calls
      SH
      File.chmod(0o755, "#{dir}/bundle")
      env = { "PATH" => "#{dir}:#{ENV.fetch('PATH')}", "SIGFACTORY_CHECKER" => nil, "SCARP_EXECUTABLE" => nil }

      system(env, "bash", File.join(__dir__, "rename_app.sh"), pin, app, "#{dir}/run", "shipped-off", exception: true)
      assert_equal ["order.rbs"], Dir.children("#{checked}/sig")
      assert File.file?("#{checked}/app/views/order.html.erb")
      assert_includes IO.popen(["git", "-C", checked, "ls-files"], &:read), "app/views/order.html.erb"
      # Every setting writes the texts the gem's checker reads.
      assert_equal ["#{dir}/run/compiled default default"], File.readlines("#{app}/calls", chomp: true)

      File.write("#{app}/calls", "")
      system(env, "bash", File.join(__dir__, "rename_app.sh"), pin, app, "#{dir}/tests", "tests", exception: true)
      assert_equal ["#{dir}/tests/compiled scarp default"], File.readlines("#{app}/calls", chomp: true)
      assert_equal 'check "test", "spec"', File.read("#{dir}/tests/checked/Steepfile").chomp
      assert_empty File.read("#{app}/Steepfile")

      switches = { "shipped-on" => %w[types_from_bodies], "bare-on" => %w[types_from_bodies], "bare-off" => [],
                   "templates" => %w[check_templates], "templates-on" => %w[check_templates types_from_bodies] }
      switches.each do |mode, on|
        File.write("#{app}/calls", "")
        File.write("#{app}/config/sigfactory.rb", "")
        system(env, "bash", File.join(__dir__, "rename_app.sh"), pin, app, "#{dir}/#{mode}", mode, "#{dir}/scarp", exception: true)
        checker = %w[shipped-on templates-on].include?(mode) ? "scarp #{dir}/scarp" : "default default"
        expected = ["facts default default", "rbs #{checker}", "#{dir}/#{mode}/compiled default default"]
        assert_equal expected, File.readlines("#{app}/calls", chomp: true), mode
        assert_equal on, File.read("#{app}/config/sigfactory.rb").scan(/Sigfactory\.(\w+) = true/).flatten, mode
      end

    end
  end
end

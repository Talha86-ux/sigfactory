# frozen_string_literal: true

# Exercise the shell that owns the servers. A small shop boot stands in
# for Bundler so the tests can also make it fail before it is ready.
require "minitest/autorun"
require "open3"
require "tmpdir"

class ConformanceServersTest < Minitest::Test
  def run_shop(kind)
    Dir.mktmpdir do |dir|
      bundle = File.join(dir, "bundle")
      File.write(bundle, <<~'SH')
        #!/usr/bin/env bash
        set -eu
        if [[ $5 == shop.rb ]]; then echo alone; exit 0; fi
        folder=$6
        echo "$PPID" > "$folder/parent"
        [[ $7 != broken ]] || exit 1
        touch "$folder/ready"
        read -r command < "$folder/requests"
        [[ $command == stop && $7 != crash ]]
      SH
      File.chmod(0o755, bundle)
      script = <<~'SH'
        set -euo pipefail
        root=$PWD
        evidence=()
        conformance_bundle() { :; }
        source ./conformance_servers.sh
        serving=conformance-$1
        start_server conformance "$1"
        folder=$servers/$serving
        if [[ $1 == broken ]]; then
          (run_conformance shop.rb)
        else
          until [[ -f $folder/ready ]]; do sleep 0.01; done
        fi
        [[ $(cat "$folder/parent") == "$$" ]]
        stop_servers
        [[ ! -d $servers ]]
      SH
      Open3.capture3({ "PATH" => "#{dir}:#{ENV.fetch("PATH")}", "TMPDIR" => dir },
                     "timeout", "10", "bash", "-c", script, "shop", kind, chdir: __dir__)
    end
  end

  def test_the_shell_can_wait_for_the_server_it_started
    _, error, status = run_shop("plain")
    assert status.success?, error
  end

  def test_a_failed_boot_leaves_the_step_to_run_alone
    output, error, status = run_shop("broken")
    assert status.success?, error
    assert_equal "alone\n", output
  end

  def test_a_server_that_fails_after_boot_fails_the_run
    _, error, status = run_shop("crash")
    assert_equal 1, status.exitstatus, error
  end
end

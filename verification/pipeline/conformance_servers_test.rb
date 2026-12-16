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
        if [[ $7 == broken ]]; then
          until [[ -f $folder/group ]]; do sleep 0.01; done
          echo "conformance_server: a child would run Interceptor" >&2
          exit 1
        fi
        # A slow boot is still booting when the shell sends its stop.
        [[ $7 != slow ]] || sleep 1
        [[ $7 != stuck ]] || sleep 30
        # As the server does: the requests are open before ready.
        exec 3<> "$folder/requests"
        touch "$folder/ready"
        read -r command <&3
        if [[ $7 == split ]]; then
          printf 1 > "$command/reply"
          sleep 1.3
          printf '0\n' > "$command/reply"
          read -r command <&3
        elif [[ $7 == lost ]]; then
          exit 1
        elif [[ $7 == hang ]]; then
          sleep 30
        fi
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
        if [[ $1 == stuck ]]; then
          # Two steps that wait one after the other share the one bound.
          export SIGFACTORY_SERVER_SECONDS=2
          started=$SECONDS
          (run_conformance shop.rb)
          (run_conformance shop.rb)
          echo "waited $((SECONDS - started < 4 ? 1 : 2)) bound"
          status=0
          stop_servers || status=$?
          echo "stop $status"
          exit 0
        elif [[ $1 == hang ]]; then
          export SIGFACTORY_SERVER_SECONDS=1 SIGFACTORY_CONFORMANCE_SECONDS=1
          status=0
          (run_conformance shop.rb) || status=$?
          echo "$status"
          # The next step of the kind runs alone.
          (run_conformance shop.rb)
          status=0
          stop_servers || status=$?
          echo "stop $status"
          exit 0
        elif [[ $1 == slow ]]; then
          until [[ -f $folder/parent ]]; do sleep 0.01; done
        elif [[ $1 == split || $1 == lost ]]; then
          status=0
          (run_conformance shop.rb) || status=$?
          echo "$status"
        elif [[ $1 == broken ]]; then
          (touch "$folder/group"; run_conformance shop.rb & wait "$!")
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

  def test_a_stop_sent_while_the_server_boots_is_not_lost
    _, error, status = run_shop("slow")
    assert status.success?, error
  end

  def test_a_boot_that_does_not_end_is_bounded
    output, error, status = run_shop("stuck")
    assert status.success?, error
    assert_equal "alone\nalone\nwaited 1 bound\nstop 1\n", output
    assert_includes error, "did not boot in 2 seconds, so shop.rb runs alone"
    assert_includes error, "did not boot in 2 seconds, so it was killed"
  end

  def test_a_served_conformance_that_does_not_end_is_bounded
    output, error, status = run_shop("hang")
    assert status.success?, error
    assert_equal "1\nalone\nstop 1\n", output
    assert_includes error, "shop.rb did not end in 1 seconds in the conformance server of conformance-hang, so the later steps of its kind run alone"
    assert_includes error, "did not end in 1 seconds after stop, so it was killed with its children"
  end

  def test_a_failed_boot_leaves_the_step_to_run_alone
    output, error, status = run_shop("broken")
    assert status.success?, error
    assert_equal "alone\n", output
    assert_includes error, "conformance_server: a child would run Interceptor"
  end

  def test_a_server_that_fails_after_boot_fails_the_run
    _, error, status = run_shop("crash")
    assert_equal 1, status.exitstatus, error
  end

  def test_a_timeout_after_the_first_digit_does_not_turn_ten_into_success
    output, error, status = run_shop("split")
    assert status.success?, error
    assert_equal "10\n", output
  end

  def test_a_server_that_dies_during_a_request_does_not_leave_the_step_waiting
    output, error, status = run_shop("lost")
    assert_equal 1, status.exitstatus, error
    assert_equal "1\n", output
    assert_includes error, "ended before shop.rb did"
  end
end

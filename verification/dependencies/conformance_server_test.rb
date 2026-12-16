# frozen_string_literal: true

# Holds conformance_server.rb to its promises on an invented application:
# each child starts from the booted parent and from no other child, it
# prints what the boot printed before its own output, its status comes
# back, its evidence is what the same conformance leaves when it boots
# alone, and the server leaves none of its own; and it serves no boot
# whose fork hooks would make a child differ from a fresh boot.

require "minitest/autorun"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

class ConformanceServerTest < Minitest::Test
  SERVER = File.expand_path("conformance_server.rb", __dir__)
  EVIDENCE = File.expand_path("run_evidence.rb", __dir__)

  # The application: its boot notes the database it was given and loads a
  # library of the standard library, whose methods the evidence lists.
  ENVIRONMENT = <<~RUBY
    require "shellwords"
    BOOTED = ["booted on \#{ENV.fetch("DATABASE_URL", "no database")}"]
    Shellwords.split("a b")
    warn "boot says hello"
  RUBY

  FORM = File.expand_path("../contracts/conformance", __dir__)

  # A conformance that loads the form and boots the application, as
  # Conformance.run does (in a child of the server the boot is done
  # already), changes what the boot left, prints what it found, and exits
  # with the status its argument names.
  def conformance(name)
    <<~RUBY
      require_relative #{FORM.inspect}
      require File.expand_path("config/environment")
      $stdout.puts JSON.generate(name: #{name.inspect}, found: BOOTED.dup, argv: ARGV, program: $PROGRAM_NAME == __FILE__)
      BOOTED << #{name.inspect}
      Shellwords.escape("x y")
      exit Integer(ARGV.fetch(0))
    RUBY
  end

  def setup
    @dir = Dir.mktmpdir
    @app = File.join(@dir, "app")
    FileUtils.mkdir_p(File.join(@app, "config"))
    File.write(File.join(@app, "config", "environment.rb"), ENVIRONMENT)
    @conformances = %w[first second].to_h do |name|
      path = File.join(@dir, "#{name}_conformance.rb")
      File.write(path, conformance(name))
      [name, path]
    end
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  # No variable of Bundler's reaches the server: a Bundler that ran would
  # resolve, and write, a lock.
  def environment(evidence)
    ENV.keys.grep(/\ABUNDLE|\ARUBY(OPT|LIB)\z/).to_h { [_1, nil] }
      .merge("SIGFACTORY_RUN_EVIDENCE" => evidence, "SIGFACTORY_REACHED" => nil, "SIGFACTORY_INVENTORY" => nil, "DATABASE_URL" => nil)
  end

  # Starts a server, hands it the requests, each [name, status], and gives
  # each one's [status, stdout, stderr], with what the evidence folder holds.
  def served(kind, requests, evidence: File.join(@dir, "evidence"), place: @app)
    folder = File.join(@dir, "server")
    FileUtils.mkdir_p([folder, evidence])
    File.mkfifo(File.join(folder, "requests"))
    pid = Process.spawn(environment(evidence), RbConfig.ruby, "-r", EVIDENCE, SERVER, folder, kind,
      chdir: @app, out: File.join(folder, "boot.out"), err: File.join(folder, "boot.err"), in: File::NULL)
    sleep 0.05 until File.file?(File.join(folder, "ready")) || Process.wait(pid, Process::WNOHANG)
    assert File.file?(File.join(folder, "ready")), File.read(File.join(folder, "boot.err"))
    channel = File.open(File.join(folder, "requests"), "r+")
    places = requests.each_with_index.map do |(name, status), index|
      request = File.join(@dir, "request#{index}")
      FileUtils.mkdir_p(request)
      File.mkfifo(File.join(request, "reply"))
      File.binwrite(File.join(request, "request"), ["observed", File.realpath(place), File.join(place, "Gemfile"), @conformances.fetch(name), status.to_s].map { "#{_1}\0" }.join)
      reply = File.open(File.join(request, "reply"), "r+")
      channel.puts(request)
      channel.flush
      [request, reply]
    end
    results = places.map do |request, reply|
      status = Integer(reply.gets)
      reply.close
      read = ->(file) { File.file?(file) ? File.read(file) : nil }
      [status, read.(File.join(request, "stdout")), read.(File.join(request, "stderr"))]
    end
    channel.puts("stop")
    channel.flush
    Process.wait(pid)
    [results, Dir.children(evidence).sort]
  end

  def test_each_child_starts_from_the_boot_and_from_no_other_child
    (results, = served("plain", [["first", 0], ["second", 3], ["first", 0]]))
    assert_equal [0, 3, 0], results.map(&:first)
    found = results.map { JSON.parse(_2.lines.last) }
    assert_equal [["booted on no database"]] * 3, found.map { _1.fetch("found") }
    assert_equal %w[first second first], found.map { _1.fetch("name") }
    assert found.all? { _1.fetch("program") }, "the conformance runs as the program"
    assert_equal [["0"], ["3"], ["0"]], found.map { _1.fetch("argv") }
    assert results.all? { _3.start_with?("boot says hello\n") }, "each child prints what the boot printed first"
  end

  def test_the_memory_kind_boots_on_a_database_in_memory
    (results, = served("memory", [["first", 0]]))
    assert_equal ["booted on sqlite3::memory:"], JSON.parse(results.first[1].lines.last).fetch("found")
  end

  # Active Support's fork hook, with callbacks made in the files the server
  # trusts, as Rails registers them.
  TRACKER = <<~RUBY
    module ActiveSupport
      module ForkTracker
        module CoreExt
          def _fork
            super.tap { ForkTracker.instance_variable_get(:@callbacks).each(&:call) if _1.zero? }
          end
        end
        @callbacks = [
          eval("proc { BOOTED << 'pools dropped' }", binding, "/gems/activerecord/lib/active_record/connection_adapters/pool_config.rb"),
        ]
      end
    end
    Process.singleton_class.prepend(ActiveSupport::ForkTracker::CoreExt)
  RUBY

  # Starts a server on the application and gives its exit status and what
  # it printed, for a boot it does not serve.
  def refused(kind = "plain")
    folder = File.join(@dir, "server")
    FileUtils.mkdir_p(folder)
    File.mkfifo(File.join(folder, "requests"))
    pid = Process.spawn(environment(File.join(@dir, "evidence")), RbConfig.ruby, "-r", EVIDENCE, SERVER, folder, kind,
      chdir: @app, out: File.join(folder, "boot.out"), err: File.join(folder, "boot.err"), in: File::NULL)
    sleep 0.05 until Process.wait(pid, Process::WNOHANG) || File.file?(File.join(folder, "ready"))
    if File.file?(File.join(folder, "ready"))
      File.write(File.join(folder, "requests"), "stop\n")
      Process.wait(pid)
      flunk "the server serves"
    end
    status = $?
    [status.exitstatus, File.read(File.join(folder, "boot.err"))]
  end

  # Rails' own callbacks run in each child, as they restore what a fresh
  # boot holds, and a conformance that raises ends as a program does:
  # status 1 and the error on its stderr.
  def test_a_child_runs_rails_fork_callbacks_and_ends_as_a_program_does
    File.write(File.join(@app, "config", "environment.rb"), ENVIRONMENT + TRACKER)
    (results, = served("plain", [["first", 0], ["second", "not a number"]]))
    assert_equal [0, 1], results.map(&:first)
    assert_equal ["booted on no database", "pools dropped"], JSON.parse(results.first[1].lines.last).fetch("found")
    assert_match(/invalid value for Integer\(\): "not a number" \(ArgumentError\)/, results.last.last)
  end

  # Another gem's hook on Process._fork (the debug gem has one) runs in a
  # forked child and never in a process that boots alone: such a boot is
  # not served, and neither is one whose Active Support hook holds a
  # callback of another file.
  def test_a_boot_with_another_fork_hook_is_not_served
    File.write(File.join(@app, "config", "environment.rb"), ENVIRONMENT + <<~RUBY)
      module Interceptor
        def _fork = super
      end
      Process.singleton_class.prepend(Interceptor)
    RUBY
    status, said = refused
    assert_equal 1, status
    assert_match(/a child would run Interceptor, which a process booted alone does not, so the conformances boot alone/, said)
  end

  def test_a_boot_with_another_after_fork_callback_is_not_served
    File.write(File.join(@app, "config", "environment.rb"), ENVIRONMENT + TRACKER + <<~RUBY)
      ActiveSupport::ForkTracker.instance_variable_get(:@callbacks) << eval("proc {}", binding, "/gems/session/lib/session.rb")
    RUBY
    status, said = refused
    assert_equal 1, status
    assert_match(%r{a child would run an after-fork callback of /gems/session/lib/session\.rb, which}, said)
  end

  # sqlite3's hook closes the writable databases a child inherits: with
  # none open it has nothing to undo, and the boot is served.
  SQLITE = <<~RUBY
    module SQLite3
      module ForkSafety
        Database = Struct.new(:closed?, :readonly?) do
          def weakref_alive? = true
        end
        module CoreExt
          def _fork = super
        end
        @databases = [Database.new(true, false), Database.new(false, true)]
      end
    end
    Process.singleton_class.prepend(SQLite3::ForkSafety::CoreExt)
  RUBY

  def test_a_boot_with_sqlites_hook_and_nothing_open_is_served
    File.write(File.join(@app, "config", "environment.rb"), ENVIRONMENT + TRACKER + SQLITE)
    (results, = served("plain", [["first", 0]]))
    assert_equal [0], results.map(&:first)
  end

  def test_a_boot_that_left_a_writable_sqlite_database_open_is_not_served
    File.write(File.join(@app, "config", "environment.rb"), ENVIRONMENT + SQLITE + <<~RUBY)
      SQLite3::ForkSafety.instance_variable_get(:@databases) << SQLite3::ForkSafety::Database.new(false, false)
    RUBY
    status, said = refused
    assert_equal 1, status
    assert_match(/a child would run the close of a writable sqlite database the boot left open, which/, said)
  end

  # Active Record's callback would drop a connection the boot left open,
  # and the child would connect again where a process booted alone does
  # not.
  def test_a_boot_that_left_a_connection_open_is_not_served
    pools = File.join(@app, "lib", "active_record", "connection_adapters", "abstract")
    FileUtils.mkdir_p(pools)
    File.write(File.join(pools, "connection_pool.rb"), <<~RUBY)
      module ActiveRecord
        module ConnectionAdapters
          class ConnectionPool
            def connected? = true
          end
        end
      end
    RUBY
    File.write(File.join(@app, "config", "environment.rb"), ENVIRONMENT + TRACKER + <<~RUBY)
      require_relative "../lib/active_record/connection_adapters/abstract/connection_pool"
      POOL = ActiveRecord::ConnectionAdapters::ConnectionPool.new
    RUBY
    status, said = refused
    assert_equal 1, status
    assert_match(/a child would run the drop of a database connection the boot left open, which/, said)
  end

  # What the server checks before it serves loads nothing: a file that the
  # boot leaves to autoload is loaded by the conformance, as when it boots
  # alone.
  def test_the_check_loads_nothing
    File.write(File.join(@app, "config", "tracker.rb"), "BOOTED << 'loaded'\nmodule ActiveSupport::ForkTracker; module CoreExt; end; end\n")
    File.write(File.join(@app, "config", "environment.rb"), ENVIRONMENT + <<~RUBY)
      module ActiveSupport
        autoload :ForkTracker, File.expand_path("tracker.rb", __dir__)
      end
    RUBY
    (results, = served("plain", [["first", 0]]))
    assert_equal ["booted on no database"], JSON.parse(results.first[1].lines.last).fetch("found")
  end

  def test_a_request_from_another_folder_is_refused
    other = File.join(@dir, "other")
    FileUtils.mkdir_p(other)
    (results, = served("plain", [["first", 0]], place: other))
    assert_equal 2, results.first.first
    assert_match(/runs in .*other.*, not in /, results.first.last)
  end

  def test_a_child_leaves_the_evidence_a_conformance_that_booted_alone_leaves
    alone = File.join(@dir, "alone")
    FileUtils.mkdir_p(alone)
    _, error, status = Open3.capture3(environment(alone), RbConfig.ruby, "-r", EVIDENCE, @conformances.fetch("first"), "0", chdir: @app)
    assert status.success?, error
    (results, listed = served("plain", [["first", 0]]))
    assert_equal 0, results.first.first, results.first.last
    assert_equal %w[first_conformance.closure first_conformance.json], listed, "the server leaves no evidence of its own"
    closure = File.read(File.join(@dir, "evidence", "first_conformance.closure"))
    assert_includes closure, "Shellwords#shellsplit", "the child holds the methods the boot ran"
    assert_includes closure, "Shellwords#shellescape", "the child holds the methods it ran"
    assert_equal File.read(File.join(alone, "first_conformance.closure")), closure
    assert_equal File.read(File.join(alone, "first_conformance.json")), File.read(File.join(@dir, "evidence", "first_conformance.json"))
  end
end

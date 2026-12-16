# frozen_string_literal: true

# Holds conformance_server.rb to its promises on an invented application:
# each child starts from the booted parent and from no other child, it
# prints what the boot printed before its own output, its status comes
# back, its evidence is what the same conformance leaves when it boots
# alone, and the server leaves none of its own.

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

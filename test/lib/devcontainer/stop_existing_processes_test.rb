# frozen_string_literal: true

require "fileutils"
require "json"
require "minitest/autorun"
require "open3"
require "rbconfig"
require "socket"
require "tmpdir"
require "timeout"

class StopExistingProcessesTest < Minitest::Test
  SCRIPT = File.expand_path("../../../script/stop-existing-processes", __dir__)
  VITE_START_SCRIPT = File.expand_path("../../../demo/script/start-vite", __dir__)

  def setup
    @directory = Dir.mktmpdir("stop processes-test", File.expand_path("../../..", __dir__))
    FileUtils.mkdir_p(File.join(@directory, "bin"))
    FileUtils.mkdir_p(File.join(@directory, "demo", "tmp", "pids"))
    FileUtils.touch(File.join(@directory, "demo", "tmp", "pids", "css-ready"))
    write_executable("bin/overmind", <<~SH)
      printf '%s\\n' "$*" >> "$OVERMIND_ARGS"
      if [ "$1" = "run" ]; then shift; exec "$@"; fi
      if [ "$1" = "status" ]; then
        if [ "$STATUS_FAIL" = "1" ]; then exit 70; fi
        if [ -e "$QUIT_MARKER" ]; then
          count=0
          [ -f "$STATUS_COUNT" ] && count=$(cat "$STATUS_COUNT")
          count=$((count + 1))
          printf '%s' "$count" > "$STATUS_COUNT"
          if [ ! -e ./.overmind.sock ]; then touch "$EARLY_SOCKET_REMOVAL"; fi
          [ "$count" -gt "$STATUS_BUSY_COUNT" ] && exit 1
        fi
        exit 0
      fi
      if [ "$1" = "quit" ]; then
        [ "$QUIT_STATUS" -eq 0 ] || exit "$QUIT_STATUS"
        touch "$QUIT_MARKER"
        exit 0
      fi
    SH
  end

  def teardown
    stop_unrelated_process
    FileUtils.remove_entry(@directory)
  end

  def test_removes_stale_pidfiles_without_signaling_reused_pids
    @unrelated_pid = Process.spawn("sleep", "60")
    File.write(File.join(@directory, "demo", "tmp", "pids", "css.pid"), "#{@unrelated_pid}\n")
    UNIXServer.new(File.join(@directory, ".overmind.sock")).close

    _stdout, stderr, status = run_script(managed: true)

    assert status.success?, stderr
    assert Process.kill(0, @unrelated_pid), "the process referenced by the stale pidfile must survive"
    refute_path_exists File.join(@directory, "demo", "tmp", "pids", "css.pid")
    refute_path_exists File.join(@directory, "demo", "tmp", "pids", "css-ready")
    refute_path_exists File.join(@directory, ".overmind.sock")
    refute_path_exists File.join(@directory, "socket-removed-early")
    assert_includes File.read(File.join(@directory, "overmind-args")), "quit --network unix --socket ./.overmind.sock\n"
    assert_equal "3", File.read(File.join(@directory, "status-count"))
  end

  def test_stops_a_live_debug_rails_process_before_removing_its_pidfile
    assert_owned_process_stopped("server.pid", "rails", "server", "-p", "4000")
  end

  def test_stops_a_live_puma_process_before_removing_its_pidfile
    assert_owned_process_stopped("server.pid", "puma", process_title: "puma 8.0.2 (tcp://localhost:4000) [demo]")
  end

  def test_stops_a_live_vite_mode_process_before_removing_its_pidfile
    port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
    assert_owned_process_stopped("vite.pid", "vite", "--mode", "development", vite_port: port)
  end

  def test_stops_npm_vite_and_its_listener_without_an_overmind_socket
    assert_vite_listener_stopped({ "npm_config_offline" => "true", "npm_config_yes" => "false" }, "npx", "vite", "--mode", "development")
  end

  def test_vite_launcher_records_the_listener_pid
    FileUtils.mkdir_p(File.join(@directory, "demo", "bin"))
    write_executable("demo/bin/vite", 'exec "$VITE_RUBY_VITE_BIN_PATH" --mode development')
    assert_vite_listener_stopped({}, "bash", VITE_START_SCRIPT) do |pidfile, listener_pid|
      assert_equal "#{listener_pid}\n", File.read(pidfile)
      assert_equal @app_pid, listener_pid
    end
  end

  def test_keeps_vite_pidfile_if_an_unverified_listener_still_owns_the_port
    listener = TCPServer.new("127.0.0.1", 0)
    pidfile = File.join(@directory, "demo", "tmp", "pids", "vite.pid")
    File.write(pidfile, "#{Process.pid}\n")

    _stdout, stderr, status = run_script(vite_port: listener.addr[1])

    refute status.success?
    assert_includes stderr, "Vite port #{listener.addr[1]} is still in use"
    assert_path_exists pidfile
  ensure
    listener&.close
  end

  def test_native_cleanup_uses_the_configured_overmind_socket
    socket = "custom.sock"
    path = File.join(@directory, socket)
    UNIXServer.new(path).close

    _stdout, stderr, status = run_script(socket: socket)

    assert status.success?, stderr
    assert_includes File.readlines(File.join(@directory, "overmind-args")), "quit --network unix --socket #{socket}\n"
    refute_path_exists path
  end

  def test_does_not_stop_an_unrelated_process_with_a_puma_config_argument
    demo_directory = File.join(@directory, "demo")
    app_script = File.join(demo_directory, "bin", "unrelated")
    FileUtils.mkdir_p(File.dirname(app_script))
    File.write(app_script, 'File.write(ENV.fetch("READY_MARKER"), "ready"); sleep 60')
    ready_marker = File.join(@directory, "ready")
    @unrelated_pid = Process.spawn(
      { "READY_MARKER" => ready_marker },
      [RbConfig.ruby, "ruby"],
      app_script,
      "config/puma.rb",
      chdir: demo_directory,
      out: File::NULL,
      err: File::NULL
    )
    Timeout.timeout(10) { sleep 0.01 until File.exist?(ready_marker) }
    pidfile = File.join(@directory, "demo", "tmp", "pids", "server.pid")
    File.write(pidfile, "#{@unrelated_pid}\n")

    _stdout, stderr, status = run_script

    assert status.success?, stderr
    assert Process.kill(0, @unrelated_pid), "an unrelated process with a puma config argument must survive"
    refute_path_exists pidfile
  end

  def test_keeps_the_socket_and_pidfiles_when_quit_fails
    UNIXServer.new(File.join(@directory, ".overmind.sock")).close
    pidfile = File.join(@directory, "demo", "tmp", "pids", "css.pid")
    File.write(pidfile, "123\n")

    _stdout, stderr, status = run_script(quit_status: 31)

    assert_equal 31, status.exitstatus
    assert_includes stderr, "Could not stop Overmind"
    assert_path_exists File.join(@directory, ".overmind.sock")
    assert_path_exists pidfile
  end

  def test_removes_a_stale_socket_that_refuses_connections
    socket_path = File.join(@directory, ".overmind.sock")
    UNIXServer.new(socket_path).close

    _stdout, stderr, status = run_script(status_fail: true)

    assert status.success?, stderr
    refute_path_exists socket_path
  end

  def test_keeps_a_live_socket_when_overmind_cannot_verify_it
    socket_path = File.join(@directory, ".overmind.sock")
    server = UNIXServer.new(socket_path)

    _stdout, stderr, status = run_script(status_fail: true)

    refute status.success?
    assert_includes stderr, "Could not verify Overmind"
    assert_path_exists socket_path
  ensure
    server&.close
  end

  private

  def assert_vite_listener_stopped(environment, *command)
    demo_directory = File.join(@directory, "demo")
    vite = File.join(demo_directory, "node_modules", ".bin", "vite")
    FileUtils.mkdir_p(File.dirname(vite))
    ready = File.join(demo_directory, "vite-port")
    File.write(vite, <<~JS)
      #!/usr/bin/env node
      const server = require('node:net').createServer()
      server.listen(0, '127.0.0.1', () => {
        const fs = require('node:fs')
        fs.writeFileSync(#{(ready + ".tmp").inspect}, JSON.stringify([server.address().port, process.pid]))
        fs.renameSync(#{(ready + ".tmp").inspect}, #{ready.inspect})
      })
      process.on('SIGTERM', () => {
        process.chdir('..')
        setTimeout(() => server.close(), 500)
      })
    JS
    FileUtils.chmod(0o755, vite)
    @app_pid = Process.spawn(
      environment, *command,
      chdir: demo_directory, out: File::NULL, err: File::NULL, pgroup: true
    )
    Timeout.timeout(10) { sleep 0.05 until File.exist?(ready) }
    port, listener_pid = JSON.parse(File.read(ready))
    pidfile = File.join(demo_directory, "tmp", "pids", "vite.pid")
    if block_given?
      yield pidfile, listener_pid
    else
      File.write(pidfile, "#{@app_pid}\n")
    end

    _stdout, stderr, status = run_script(vite_port: port)

    assert status.success?, stderr
    assert_raises(Errno::ECONNREFUSED) { TCPSocket.open("127.0.0.1", port, &:close) }
    Timeout.timeout(10) { Process.wait(@app_pid) }
    @app_pid = nil
    refute_path_exists pidfile
  ensure
    if @app_pid
      begin
        Process.kill("KILL", -@app_pid)
      rescue Errno::ESRCH
        nil
      ensure
        stop_app_process
      end
    end
  end

  def run_script(quit_status: 0, status_fail: false, status_busy_count: 2, managed: false, socket: nil, vite_port: nil)
    Open3.capture3(
      {
        "PATH" => "#{File.join(@directory, 'bin')}:#{ENV.fetch('PATH')}",
        "OVERMIND_ARGS" => File.join(@directory, "overmind-args"),
        "QUIT_MARKER" => File.join(@directory, "quit"),
        "QUIT_STATUS" => quit_status.to_s,
        "STATUS_FAIL" => status_fail ? "1" : "0",
        "STATUS_BUSY_COUNT" => status_busy_count.to_s,
        "STATUS_COUNT" => File.join(@directory, "status-count"),
        "EARLY_SOCKET_REMOVAL" => File.join(@directory, "socket-removed-early"),
        "OVERMIND_SOCKET" => socket,
        "VITE_RUBY_PORT" => vite_port&.to_s
      },
      "bash",
      SCRIPT,
      *(managed ? ["--managed"] : []),
      chdir: @directory
    )
  end

  def assert_owned_process_stopped(pidfile_name, executable, *arguments, process_title: nil, vite_port: nil)
    demo_directory = File.join(@directory, "demo")
    app_script = File.join(demo_directory, "bin", executable)
    FileUtils.mkdir_p(File.dirname(app_script))
    File.write(
      app_script,
      <<~RUBY
        Process.setproctitle(ENV.fetch("PROCESS_TITLE")) if ENV.key?("PROCESS_TITLE")
        Signal.trap("TERM") { File.write(ENV.fetch("TERM_MARKER"), "term"); exit 0 }
        File.write(ENV.fetch("READY_MARKER"), "ready")
        sleep 60
      RUBY
    )
    term_marker = File.join(@directory, "term")
    ready_marker = File.join(@directory, "ready")
    @app_pid = Process.spawn(
      { "TERM_MARKER" => term_marker, "READY_MARKER" => ready_marker, "PROCESS_TITLE" => process_title },
      [RbConfig.ruby, "ruby"],
      app_script,
      *arguments,
      chdir: demo_directory,
      out: File::NULL,
      err: File::NULL
    )
    Timeout.timeout(10) { sleep 0.01 until File.exist?(ready_marker) }
    pidfile = File.join(@directory, "demo", "tmp", "pids", pidfile_name)
    File.write(pidfile, "#{@app_pid}\n")

    _stdout, stderr, status = run_script(vite_port: vite_port)

    assert status.success?, stderr
    Timeout.timeout(10) { Process.wait2(@app_pid) }
    assert_equal "term", File.read(term_marker)
    @app_pid = nil
    refute_path_exists pidfile
  ensure
    stop_app_process
  end

  def write_executable(path, body)
    full_path = File.join(@directory, path)
    File.write(full_path, "#!/bin/sh\n#{body}\n")
    FileUtils.chmod(0o755, full_path)
  end

  def stop_unrelated_process
    return unless @unrelated_pid

    Process.kill("TERM", @unrelated_pid)
    Process.wait(@unrelated_pid)
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  end

  def stop_app_process
    return unless @app_pid

    Process.kill("KILL", @app_pid)
    Process.wait(@app_pid)
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  end
end

# frozen_string_literal: true

require "fileutils"
require "minitest/autorun"
require "rbconfig"
require "socket"
require "tmpdir"
require "timeout"

class DevScriptTest < Minitest::Test
  SCRIPT = File.expand_path("../../../script/dev", __dir__)

  def setup
    @directory = Dir.mktmpdir("dev-script-test", File.expand_path("../../..", __dir__))
    FileUtils.mkdir_p(File.join(@directory, "bin"))
    FileUtils.mkdir_p(File.join(@directory, "script"))
    FileUtils.mkdir_p(File.join(@directory, "demo", "app", "assets", "builds"))
    FileUtils.mkdir_p(File.join(@directory, "demo", "tmp", "pids"))

    write_executable("bin/git", 'printf "%s\\n" "$TEST_LOCK"')
    write_executable("bin/setsid", "Process.setsid; exec(*ARGV)", interpreter: RbConfig.ruby)
    write_executable("bin/flock", <<~RUBY, interpreter: RbConfig.ruby)
      file = File.for_fd(Integer(ARGV.last))
      if ARGV.first == "-u"
        exit(file.flock(File::LOCK_UN) ? 0 : 1)
      end
      conflict_code = Integer(ARGV[ARGV.index("-E") + 1])
      exit(file.flock(File::LOCK_EX | File::LOCK_NB) ? 0 : conflict_code)
    RUBY
    write_executable("bin/curl", <<~SH)
      #!/bin/sh
      url=
      for arg do url=$arg; done
      case "$url" in
        */healthz*)
          if [ -e "$HEALTH_MARKER" ]; then
            printf 'primer-view-components\\n200'
            exit 0
          fi
          exit 7
          ;;
        */vite-dev/@vite/client)
          [ -e "$VITE_MARKER" ] && exit 0
          exit 7
          ;;
        *) exit 7 ;;
      esac
    SH
    write_executable("bin/overmind", <<~SH)
      #!/bin/sh
      if [ "$1" = "start" ]; then
        echo started >> "$START_MARKER"
        echo "$*" >> "$OVERMIND_ARGS"
        case " $* " in
          *" --daemonize "*) exit 0 ;;
          *" --processes vite,css "*) exec sleep 60 ;;
        esac
        while [ ! -e "$READY_TRIGGER" ]; do sleep 0.1; done
        touch "$HEALTH_MARKER" "$VITE_MARKER"
        printf '%s\\n' "$CSS_PID" > "$CSS_READY_FILE"
        while [ ! -e "$STOP_TRIGGER" ]; do sleep 0.1; done
        exit 0
      fi
      exit 31
    SH
    write_executable("bin/bundle", "exit 0")
    write_executable("bin/npm", "exit 0")
    write_executable("script/stop-existing-processes", 'echo stopped >> "$STOP_MARKER"; exit "${STOP_STATUS:-0}"')
    File.write(File.join(@directory, "demo", "app", "assets", "builds", "application.css"), "css")
  end

  def teardown
    release_and_wait
    FileUtils.remove_entry(@directory)
  end

  def test_manual_start_and_attachment_start_share_one_startup_lock
    env = script_env
    first = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: log_path, err: [:child, :out])

    begin
      Timeout.timeout(10) { sleep 0.1 until File.exist?(start_marker) }
    rescue Timeout::Error
      flunk "server did not start: #{File.read(log_path)}"
    end

    second = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: log_path, err: [:child, :out])
    sleep 0.3
    assert_nil Process.waitpid(second, Process::WNOHANG)

    FileUtils.touch ready_trigger
    second_status = Timeout.timeout(10) { Process.wait2(second).last }
    assert second_status.success?
    assert_equal "started\n", File.read(start_marker)
    assert_equal "stopped\n", File.read(stop_marker)

    FileUtils.touch stop_trigger
    first_status = Timeout.timeout(10) { Process.wait2(first).last }
    assert first_status.success?
  ensure
    release_and_wait
    [first, second].compact.each do |pid|
      begin
        Process.wait(pid)
      rescue Errno::ECHILD
        nil
      end
    end
  end

  def test_inherited_startup_lock_is_released_when_the_server_is_ready
    pid = nil
    File.open(File.join(@directory, "lock"), "w") do |lock|
      assert lock.flock(File::LOCK_EX | File::LOCK_NB)
      env = script_env.merge("LOOKBOOK_START_LOCK_HELD" => "1")
      options = { chdir: @directory, out: log_path, err: [:child, :out] }
      options[9] = lock
      pid = Process.spawn(env, "bash", SCRIPT, options)

      Timeout.timeout(10) { sleep 0.1 until File.exist?(start_marker) }
      FileUtils.touch ready_trigger
      File.open(File.join(@directory, "lock"), "w") do |contender|
        Timeout.timeout(10) { sleep 0.1 until contender.flock(File::LOCK_EX | File::LOCK_NB) }
      end

      assert_nil Process.waitpid(pid, Process::WNOHANG)
    end
  ensure
    FileUtils.touch(ready_trigger)
    FileUtils.touch(stop_trigger)
    begin
      Process.wait(pid) if pid
    rescue Errno::ECHILD
      nil
    end
  end

  def test_terminal_interrupt_signals_overmind_once_under_the_startup_lock
    write_executable("bin/overmind", <<~RUBY, interpreter: RbConfig.ruby)
      %w[INT TERM].each do |signal|
        Signal.trap(signal) { File.open(ENV.fetch("SIGNALS"), "a") { |f| f.puts(signal) } }
      end
      File.write(ENV.fetch("START_MARKER"), "")
      sleep 0.05 until File.exist?(ENV.fetch("READY_TRIGGER"))
      %w[HEALTH_MARKER VITE_MARKER].each { |name| File.write(ENV.fetch(name), "") }
      File.write(ENV.fetch("CSS_READY_FILE"), ENV.fetch("CSS_PID") + "\\n")
      sleep 0.05 until File.exist?(ENV.fetch("STOP_TRIGGER"))
    RUBY
    signal_log = File.join(@directory, "signals")
    env = script_env.merge("SIGNALS" => signal_log)
    pid = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: log_path, err: [:child, :out], pgroup: true)

    Timeout.timeout(10) { sleep 0.1 until File.exist?(start_marker) }
    FileUtils.touch(ready_trigger)
    Timeout.timeout(10) { sleep 0.1 until File.exist?(env.fetch("HEALTH_MARKER")) }
    File.open(env.fetch("TEST_LOCK"), "w") do |contender|
      Timeout.timeout(10) { sleep 0.1 until contender.flock(File::LOCK_EX | File::LOCK_NB) }
      contender.flock(File::LOCK_UN)
    end

    Process.kill("INT", -pid)
    Timeout.timeout(10) { sleep 0.1 until File.exist?(signal_log) }
    File.open(env.fetch("TEST_LOCK"), "w") do |contender|
      refute contender.flock(File::LOCK_EX | File::LOCK_NB), "startup lock was not held during Overmind shutdown"
    end
    FileUtils.touch(stop_trigger)
    status = Timeout.timeout(10) { Process.wait2(pid).last }
    pid = nil

    assert_equal 130, status.exitstatus
    assert_equal ["TERM\n"], File.readlines(signal_log)
    File.open(env.fetch("TEST_LOCK"), "w") do |contender|
      assert contender.flock(File::LOCK_EX | File::LOCK_NB), "startup lock was not released after shutdown"
    end
  ensure
    if pid
      FileUtils.touch(stop_trigger)
      begin
        Process.kill("KILL", pid)
        Process.wait(pid)
      rescue Errno::ECHILD, Errno::ESRCH
        nil
      end

    end
  end

  def test_debug_stops_rails_when_the_asset_supervisor_exits
    write_executable("bin/overmind", <<~SH)
      touch "$VITE_MARKER"
      printf '%s\\n' "$CSS_PID" > "$CSS_READY_FILE"
      while [ ! -e "$STOP_TRIGGER" ]; do sleep 0.05; done
      exit 44
    SH
    FileUtils.mkdir_p(File.join(@directory, "demo", "bin"))
    write_executable("demo/bin/rails", <<~SH)
      trap 'touch "$RAILS_STOPPED"; exit 0' TERM
      touch "$HEALTH_MARKER"
      while true; do sleep 0.05; done
    SH
    rails_stopped = File.join(@directory, "rails-stopped")
    env = script_env.merge("RAILS_STOPPED" => rails_stopped)
    pid = Process.spawn(env, "bash", SCRIPT, "--debug", chdir: @directory, out: log_path, err: [:child, :out])

    Timeout.timeout(10) { sleep 0.05 until File.exist?(env.fetch("HEALTH_MARKER")) }
    FileUtils.touch(stop_trigger)
    status = Timeout.timeout(10) { Process.wait2(pid).last }
    pid = nil

    assert_equal 44, status.exitstatus
    assert_path_exists rails_stopped
    assert_includes File.read(log_path), "Lookbook assets stopped while Rails was in debug mode."
  ensure
    if pid
      FileUtils.touch(stop_trigger)
      begin
        Process.kill("TERM", pid)
        Process.wait(pid)
      rescue Errno::ECHILD, Errno::ESRCH
        nil
      end
    end
  end

  def test_debug_start_stops_when_interrupted_before_assets_are_ready
    write_executable("bin/overmind", <<~SH)
      case "$1" in
        start)
          trap 'touch "$QUIT_MARKER"' TERM
          touch "$START_MARKER"
          while [ ! -e "$QUIT_TRIGGER" ]; do sleep 0.1; done
          ;;
      esac
    SH
    env = script_env.merge(
      "QUIT_MARKER" => File.join(@directory, "quit"),
      "QUIT_TRIGGER" => File.join(@directory, "quit-trigger")
    )
    pid = Process.spawn(env, "bash", SCRIPT, "--debug", chdir: @directory, out: log_path, err: [:child, :out])

    Timeout.timeout(10) { sleep 0.1 until File.exist?(start_marker) }
    sleep 0.3
    Process.kill("TERM", pid)
    Timeout.timeout(10) { sleep 0.1 until File.exist?(env.fetch("QUIT_MARKER")) }
    File.open(env.fetch("TEST_LOCK"), "w") do |contender|
      refute contender.flock(File::LOCK_EX | File::LOCK_NB), "startup lock was released before Overmind stopped"
    end
    FileUtils.touch(env.fetch("QUIT_TRIGGER"))
    status = Timeout.timeout(10) { Process.wait2(pid).last }
    pid = nil

    assert_equal 143, status.exitstatus
    assert_path_exists env.fetch("QUIT_MARKER")
  ensure
    if pid
      FileUtils.touch(env.fetch("QUIT_TRIGGER")) if env
      begin
        Process.kill("KILL", pid)
        Process.wait(pid)
      rescue Errno::ECHILD, Errno::ESRCH
        nil
      end
    end
  end

  def test_debug_starts_an_interactive_rails_server_when_lookbook_is_already_ready
    FileUtils.mkdir_p(File.join(@directory, "demo", "bin"))
    write_executable("demo/bin/rails", 'read -r line; printf "%s\\n" "$line" > "$RAILS_INPUT"')
    FileUtils.touch [File.join(@directory, "healthy"), File.join(@directory, "vite-ready")]
    File.write(File.join(@directory, "demo", "tmp", "pids", "css-ready"), "#{Process.pid}\n")
    input, output = IO.pipe
    env = script_env.merge("RAILS_INPUT" => File.join(@directory, "rails-input"))
    pid = Process.spawn(env, "bash", SCRIPT, "--debug", chdir: @directory, in: input, out: log_path, err: [:child, :out])
    input.close
    output.write("debug prompt input\n")
    output.close

    status = Timeout.timeout(10) { Process.wait2(pid).last }

    assert status.success?, File.read(log_path)
    assert_equal "debug prompt input\n", File.read(env.fetch("RAILS_INPUT"))
    assert_equal "started\n", File.read(start_marker)
  rescue Timeout::Error
    flunk "debug process did not exit: #{File.read(log_path)}"
  ensure
    input&.close unless input&.closed?
    output&.close unless output&.closed?
    if pid
      begin
        Process.kill("KILL", pid)
        Process.wait(pid)
      rescue Errno::ECHILD, Errno::ESRCH
        nil
      end
    end
  end

  def test_debug_falls_back_to_signaling_rails_when_overmind_quit_fails
    write_executable("bin/overmind", <<~SH)
      case "$1" in
        start)
          touch "$START_MARKER"
          exec sleep 60
          ;;
        quit) exit 31 ;;
      esac
    SH
    FileUtils.mkdir_p(File.join(@directory, "demo", "bin"))
    write_executable("demo/bin/rails", "exec sleep 60")
    FileUtils.touch File.join(@directory, "vite-ready")
    File.write(File.join(@directory, "demo", "tmp", "pids", "css-ready"), "#{Process.pid}\n")
    env = script_env.merge("HEALTH_MARKER" => File.join(@directory, "never-healthy"))
    pid = Process.spawn(env, "bash", SCRIPT, "--debug", chdir: @directory, out: log_path, err: [:child, :out])

    Timeout.timeout(10) { sleep 0.1 until File.exist?(start_marker) }
    sleep 0.3
    Process.kill("TERM", pid)
    status = Timeout.timeout(10) { Process.wait2(pid).last }
    pid = nil

    assert_equal 143, status.exitstatus
  ensure
    if pid
      begin
        Process.kill("KILL", pid)
        Process.wait(pid)
      rescue Errno::ECHILD, Errno::ESRCH
        nil
      end
    end
  end

  def test_normal_start_falls_back_to_signaling_overmind_when_quit_fails
    write_executable("bin/overmind", <<~SH)
      case "$1" in
        start)
          touch "$START_MARKER"
          exec sleep 60
          ;;
        quit) exit 31 ;;
      esac
    SH
    env = script_env.merge("HEALTH_MARKER" => File.join(@directory, "never-healthy"))
    pid = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: log_path, err: [:child, :out])

    Timeout.timeout(10) { sleep 0.1 until File.exist?(start_marker) }
    sleep 0.3
    Process.kill("TERM", pid)
    status = Timeout.timeout(10) { Process.wait2(pid).last }
    pid = nil

    assert_equal 143, status.exitstatus
  ensure
    if pid
      begin
        Process.kill("KILL", pid)
        Process.wait(pid)
      rescue Errno::ECHILD, Errno::ESRCH
        nil
      end
    end
  end

  def test_stops_startup_when_existing_process_cleanup_fails
    socket = File.join(@directory, ".overmind.sock")
    UNIXServer.new(socket).close
    env = script_env.merge("STOP_STATUS" => "31")

    [env, env.merge("PRIMER_DEV_CONTAINER" => nil)].each do |child_env|
      status = Timeout.timeout(10) do
        pid = Process.spawn(child_env, "bash", SCRIPT, "--debug", chdir: @directory, out: log_path, err: [:child, :out])
        Process.wait2(pid).last
      end

      assert_equal 31, status.exitstatus
      refute_path_exists start_marker
      assert_path_exists socket
    end
  end

  def test_debug_cleanup_keeps_the_socket_when_overmind_stop_fails
    socket = File.join(@directory, ".overmind.sock")
    UNIXServer.new(socket).close
    write_executable("bin/overmind", <<~SH)
      case "$1" in
        start) exit 0 ;;
        stop) exit 31 ;;
      esac
    SH
    FileUtils.mkdir_p(File.join(@directory, "demo", "bin"))
    write_executable("demo/bin/rails", "exit 0")
    env = script_env.merge("PRIMER_DEV_CONTAINER" => nil)

    Timeout.timeout(10) do
      pid = Process.spawn(env, "bash", SCRIPT, "--debug", chdir: @directory, out: log_path, err: [:child, :out])
      Process.wait(pid)
    end

    assert_path_exists socket
  end

  def test_outside_devcontainer_keeps_the_direct_overmind_start
    env = script_env
    env["PRIMER_DEV_CONTAINER"] = nil
    FileUtils.touch ready_trigger
    FileUtils.touch stop_trigger

    status = Timeout.timeout(10) do
      pid = Process.spawn(env, "bash", SCRIPT, "--daemonize=false", chdir: @directory, out: File::NULL, err: File::NULL)
      Process.wait2(pid).last
    end

    assert status.success?
    assert_equal "start --daemonize=false\n", File.read(File.join(@directory, "overmind-args"))
    refute_path_exists File.join(@directory, "lock")
  end

  def test_ci_keeps_the_direct_overmind_start
    env = script_env
    env["CI"] = "true"
    FileUtils.touch ready_trigger
    FileUtils.touch stop_trigger

    pid = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: File::NULL, err: File::NULL)
    status = Timeout.timeout(10) { Process.wait2(pid).last }

    assert status.success?
    assert_equal "start\n", File.read(File.join(@directory, "overmind-args"))
    refute_path_exists File.join(@directory, "lock")
  end

  def test_rejects_overmind_options_before_starting
    [["-D"], ["--daemonize=true"], ["--processes", "vite,css"], ["--debug", "--show-timestamps"]].each do |args|
      _stdout, stderr, status = Open3.capture3(script_env, "bash", SCRIPT, *args, chdir: @directory)

      assert_equal 1, status.exitstatus, args.join(" ")
      assert_includes stderr, "accepts only --debug (or -d)"
    end
    refute_path_exists start_marker
    refute_path_exists stop_marker
  end

  def test_managed_start_overrides_daemonize_environment
    FileUtils.touch ready_trigger
    FileUtils.touch stop_trigger
    env = script_env.merge("OVERMIND_DAEMONIZE" => "true")
    _stdout, stderr, status = Open3.capture3(env, "bash", SCRIPT, chdir: @directory)

    assert status.success?, stderr
    args = File.read(env.fetch("OVERMIND_ARGS"))
    assert_includes args, "--daemonize=false"
    assert_includes args, "--processes vite,css,web"
  end

  private

  def start_marker
    File.join(@directory, "started")
  end

  def stop_marker
    File.join(@directory, "stopped")
  end

  def ready_trigger
    File.join(@directory, "ready")
  end

  def stop_trigger
    File.join(@directory, "stop")
  end

  def log_path
    File.join(@directory, "dev.log")
  end

  def write_executable(path, body, interpreter: "/bin/sh")
    full_path = File.join(@directory, path)
    File.write(full_path, "#!#{interpreter}\n#{body}\n")
    FileUtils.chmod(0o755, full_path)
  end

  def script_env
    {
      "PATH" => "#{File.join(@directory, 'bin')}:#{ENV.fetch('PATH')}",
      "LOOKBOOK_ROOT" => @directory,
      "LOOKBOOK_PORT" => "0",
      "PRIMER_DEV_CONTAINER" => "true",
      "CI" => nil,
      "TEST_LOCK" => File.join(@directory, "lock"),
      "HEALTH_MARKER" => File.join(@directory, "healthy"),
      "VITE_MARKER" => File.join(@directory, "vite-ready"),
      "CSS_READY_FILE" => File.join(@directory, "demo", "tmp", "pids", "css-ready"),
      "CSS_PID" => Process.pid.to_s,
      "START_MARKER" => start_marker,
      "OVERMIND_ARGS" => File.join(@directory, "overmind-args"),
      "STOP_MARKER" => stop_marker,
      "READY_TRIGGER" => ready_trigger,
      "STOP_TRIGGER" => stop_trigger
    }
  end

  def release_and_wait
    FileUtils.touch(ready_trigger) if File.exist?(@directory)
    FileUtils.touch(stop_trigger) if File.exist?(@directory)
  end
end

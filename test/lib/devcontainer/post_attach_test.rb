# frozen_string_literal: true

require "fileutils"
require "minitest/autorun"
require "open3"
require "rbconfig"
require "socket"
require "tmpdir"
require "timeout"

class PostAttachTest < Minitest::Test
  SCRIPT = File.expand_path("../../../.devcontainer/post-attach-command.sh", __dir__)
  LIBRARY = File.expand_path("../../../script/lib/lookbook.sh", __dir__)

  def setup
    @directory = Dir.mktmpdir("post-attach-test", File.expand_path("../../..", __dir__))
    FileUtils.mkdir_p(File.join(@directory, "bin"))
    FileUtils.mkdir_p(File.join(@directory, "script"))
    FileUtils.mkdir_p(File.join(@directory, "demo", "app", "assets", "builds"))
    FileUtils.mkdir_p(File.join(@directory, "demo", "tmp", "pids"))

    write_executable("bin/setsid", "Process.setsid; exec(*ARGV)", interpreter: RbConfig.ruby)
    write_executable("bin/git", <<~SH)
      if [ "$GIT_STATUS" -ne 0 ]; then exit "$GIT_STATUS"; fi
      printf '%s\\n' "$TEST_LOCK"
    SH
    write_executable("bin/flock", <<~SH)
      status=$FLOCK_STATUS
      if [ "$FLOCK_BUSY_ONCE" = "1" ] && [ ! -e "$FLOCK_BUSY_MARKER" ]; then
        touch "$FLOCK_BUSY_MARKER"
        status=99
      fi
      if [ "$status" -eq 99 ]; then
        while [ "$#" -gt 0 ]; do
          if [ "$1" = "-E" ]; then exit "$2"; fi
          shift
        done
        exit 1
      fi
      exit "$status"
    SH
    write_executable("bin/curl", <<~SH)
      url=
      for arg do url=$arg; done
      case "$url" in
        */healthz*)
          if [ -e "$HEALTH_MARKER" ]; then
            printf '%s\\n200' "$HEALTH_BODY"
            exit 0
          fi
          printf '%s\\n%s' "$INITIAL_HEALTH_BODY" "$INITIAL_HEALTH_CODE"
          exit "$HEALTH_STATUS"
          ;;
        */vite-dev/@vite/client)
          if [ -e "$VITE_MARKER" ]; then exit 0; fi
          exit "$VITE_STATUS"
          ;;
        *)
          exit 7
          ;;
      esac
    SH
    write_executable("script/dev", <<~SH)
      echo started >> "$START_MARKER"
      echo $$ >> "$DEV_PIDS"
      if [ -n "$RELEASE" ]; then
        while [ ! -e "$RELEASE" ]; do sleep 0.1; done
      fi
      if [ "$START_HEALTHY" = "1" ]; then
        touch "$HEALTH_MARKER" "$VITE_MARKER"
        printf '%s\\n' "$CSS_PID" > "$CSS_READY_FILE"
        printf 'css' > "$CSS_FILE"
      fi
      exit "$DEV_STATUS"
    SH
    File.write(File.join(@directory, "demo", "app", "assets", "builds", "application.css"), "css")
    File.write(css_ready_marker, "#{Process.pid}\n")
  end

  def teardown
    FileUtils.remove_entry(@directory)
  end

  def test_reports_lock_errors
    stdout, stderr, status = run_hook(flock_status: 70)

    assert_equal 70, status.exitstatus
    assert_includes stderr, "Could not acquire the Lookbook startup lock"
    refute_includes stdout, "already running"
  end

  def test_does_not_start_the_managed_server_in_ci
    _stdout, stderr, status = Open3.capture3(hook_env.merge("CI" => "true"), "bash", SCRIPT, chdir: @directory)

    assert status.success?, stderr
    refute_path_exists start_marker
    refute_path_exists File.join(@directory, "lock")
  end

  def test_rechecks_readiness_after_shutdown_releases_the_lock
    write_real_flock
    env = hook_env(start_healthy: true)
    FileUtils.touch health_marker
    pid = nil
    File.open(env.fetch("TEST_LOCK"), "w") do |lock|
      assert lock.flock(File::LOCK_EX | File::LOCK_NB)
      pid = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: File::NULL, err: File::NULL)
      sleep 0.3
      assert_nil Process.waitpid(pid, Process::WNOHANG), "attach reused the server during shutdown"
      FileUtils.rm(health_marker)
    end

    assert Timeout.timeout(10) { Process.wait2(pid).last.success? }
    pid = nil
    assert_equal "started\n", File.read(start_marker)
  ensure
    if pid
      begin
        Process.kill("TERM", pid)
        Process.wait(pid)
      rescue Errno::ECHILD, Errno::ESRCH
        nil
      end
    end
  end

  def test_retries_the_lock_after_another_startup_releases_it
    stdout, _stderr, status = run_hook(
      flock_busy_once: true,
      health_status: 7,
      start_healthy: true
    )

    assert status.success?
    assert_path_exists start_marker
    assert_path_exists health_marker
  end

  def test_starts_the_server_when_the_port_is_free_and_the_server_is_unready
    _stdout, stderr, status = run_hook(health_status: 7, start_healthy: true)

    assert status.success?, stderr
    assert_path_exists start_marker
    assert_path_exists health_marker
  end

  def test_starts_the_server_in_a_separate_session
    release = File.join(@directory, "release")
    env = hook_env(health_status: 7, release: release, start_healthy: true)
    hook = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: File::NULL, err: File::NULL)
    dev_pids = env.fetch("DEV_PIDS")

    Timeout.timeout(10) { sleep 0.1 until File.exist?(dev_pids) && !File.empty?(dev_pids) }
    server_pid = Integer(File.read(dev_pids))

    assert_equal server_pid, Process.getsid(server_pid)

    FileUtils.touch release
    status = Timeout.timeout(10) { Process.wait2(hook).last }
    hook = nil
    assert status.success?
  ensure
    FileUtils.touch(release) if release
    if hook
      begin
        Process.kill("TERM", hook)
        Process.wait(hook)
      rescue Errno::ESRCH, Errno::ECHILD
        nil
      end
    end
  end

  def test_waits_for_vite_and_css_even_when_rails_is_healthy
    FileUtils.touch health_marker
    FileUtils.rm(css_file)
    FileUtils.rm(css_ready_marker)

    _stdout, stderr, status = run_hook(health_status: 7, vite_status: 7, start_healthy: true)

    assert status.success?, stderr
    assert_path_exists start_marker
    assert_path_exists css_file
  end

  def test_rejects_an_unrecognized_service_on_port_4000
    server = TCPServer.new("127.0.0.1", 0)
    _stdout, stderr, status = run_hook(health_body: "another-service", lookbook_port: server.addr[1])

    assert_equal 1, status.exitstatus
    assert_includes stderr, "Port 4000 is in use by a service that is not Primer ViewComponents"
    refute_path_exists start_marker
  ensure
    server&.close
  end

  def test_rejects_a_redirect_with_the_expected_health_body
    server = TCPServer.new("127.0.0.1", 0)
    _stdout, stderr, status = run_hook(
      health_body: "primer-view-components",
      health_http_status: 302,
      lookbook_port: server.addr[1]
    )

    assert_equal 1, status.exitstatus
    assert_includes stderr, "Port 4000 is in use by a service that is not Primer ViewComponents"
    refute_path_exists start_marker
  ensure
    server&.close
  end

  def test_propagates_the_server_start_failure
    _stdout, stderr, status = run_hook(health_status: 7, dev_status: 31)

    assert_equal 31, status.exitstatus
    assert_includes stderr, File.join(@directory, "log", "codespaces-lookbook.log")
  end

  def test_propagates_git_errors
    _stdout, _stderr, status = run_hook(git_status: 128)

    assert_equal 128, status.exitstatus
    refute_path_exists start_marker
  end

  def test_times_out_when_another_startup_holds_the_lock
    _stdout, stderr, status = run_helper(
      'source "$LOOKBOOK_LIBRARY"; exec 9>"$TEST_LOCK"; lookbook_acquire_lock 1',
      flock_status: 99,
      health_status: 7
    )

    refute status.success?
    assert_includes stderr, "Timed out waiting for the Lookbook startup lock"
  end

  def test_times_out_when_the_server_does_not_become_ready
    command = <<~SH
      source "$LOOKBOOK_LIBRARY"
      sleep 60 &
      pid=$!
      trap 'kill -TERM "$pid" 2>/dev/null; wait "$pid" 2>/dev/null || true' EXIT
      lookbook_wait_for_server "$pid" 1
    SH
    _stdout, stderr, status = run_helper(command, health_status: 7)

    refute status.success?
    assert_includes stderr, "Timed out waiting for Lookbook to become ready"
  end

  def test_concurrent_attachments_start_only_one_server
    write_real_flock
    release = File.join(@directory, "release")
    env = hook_env(health_status: 7, release: release, start_healthy: true)
    first = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: File::NULL, err: File::NULL)

    Timeout.timeout(10) { sleep 0.1 until File.exist?(start_marker) }
    second = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: File::NULL, err: File::NULL)
    sleep 0.2
    assert_nil Process.waitpid(second, Process::WNOHANG)

    FileUtils.touch release
    Timeout.timeout(10) do
      Process.wait(first)
      Process.wait(second)
    end
    assert_equal "started\n", File.read(start_marker)
  ensure
    FileUtils.touch(release) if release
    [first, second].compact.each do |pid|
      begin
        Process.wait(pid)
      rescue Errno::ECHILD
        nil
      end
    end
  end

  def test_startup_keeps_the_lock_when_the_attaching_process_exits
    write_real_flock
    release = File.join(@directory, "release")
    env = hook_env(health_status: 7, release: release, start_healthy: true)
    first = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: File::NULL, err: File::NULL)
    Timeout.timeout(10) { sleep 0.1 until File.exist?(start_marker) }
    Process.kill("TERM", first)
    Process.wait(first)
    first = nil

    second = Process.spawn(env, "bash", SCRIPT, chdir: @directory, out: File::NULL, err: File::NULL)
    sleep 0.3

    assert_nil Process.waitpid(second, Process::WNOHANG)
    assert_equal "started\n", File.read(start_marker)

    FileUtils.touch release
    status = Timeout.timeout(10) { Process.wait2(second).last }
    second = nil
    assert status.success?
  ensure
    FileUtils.touch(release) if release
    [first, second].compact.each do |pid|
      Process.kill("TERM", pid)
      Process.wait(pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end
  end

  private

  def write_real_flock
    write_executable("bin/flock", <<~RUBY, interpreter: RbConfig.ruby)
      file = File.for_fd(Integer(ARGV.last))
      if ARGV.first == "-u"
        exit(file.flock(File::LOCK_UN) ? 0 : 1)
      end
      conflict_code = Integer(ARGV[ARGV.index("-E") + 1])
      exit(file.flock(File::LOCK_EX | File::LOCK_NB) ? 0 : conflict_code)
    RUBY
  end

  def start_marker
    File.join(@directory, "started")
  end

  def health_marker
    File.join(@directory, "healthy")
  end

  def vite_marker
    File.join(@directory, "vite-ready")
  end

  def css_file
    File.join(@directory, "demo", "app", "assets", "builds", "application.css")
  end

  def css_ready_marker
    File.join(@directory, "demo", "tmp", "pids", "css-ready")
  end

  def write_executable(path, body, interpreter: "/bin/sh")
    full_path = File.join(@directory, path)
    File.write(full_path, "#!#{interpreter}\n#{body}\n")
    FileUtils.chmod(0o755, full_path)
  end

  def run_helper(command, **options)
    env = hook_env(**options).merge("LOOKBOOK_LIBRARY" => LIBRARY)
    Open3.capture3(env, "bash", "-c", command, chdir: @directory)
  end

  def run_hook(flock_status: 0, flock_busy_once: false, health_status: 0, health_body: nil, health_http_status: 200, vite_status: 0, lookbook_port: "0", dev_status: 0, start_healthy: false, release: nil, git_status: 0)
    stdout, stderr, status = Open3.capture3(
      hook_env(
        flock_status: flock_status,
        flock_busy_once: flock_busy_once,
        health_status: health_status,
        health_body: health_body,
        health_http_status: health_http_status,
        vite_status: vite_status,
        lookbook_port: lookbook_port,
        dev_status: dev_status,
        start_healthy: start_healthy,
        release: release,
        git_status: git_status
      ),
      "bash",
      SCRIPT,
      chdir: @directory
    )
    [stdout, stderr, status]
  end

  def hook_env(flock_status: 0, flock_busy_once: false, health_status: 0, health_body: nil, health_http_status: 200, vite_status: 0, lookbook_port: "0", dev_status: 0, start_healthy: false, release: nil, git_status: 0)
    {
      "PATH" => "#{File.join(@directory, 'bin')}:#{ENV.fetch('PATH')}",
      "LOOKBOOK_ROOT" => @directory,
      "LOOKBOOK_PORT" => lookbook_port.to_s,
      "PRIMER_DEV_CONTAINER" => "true",
      "CI" => nil,
      "TEST_LOCK" => File.join(@directory, "lock"),
      "START_MARKER" => start_marker,
      "DEV_PIDS" => File.join(@directory, "dev-pids"),
      "HEALTH_MARKER" => health_marker,
      "VITE_MARKER" => vite_marker,
      "CSS_FILE" => css_file,
      "CSS_READY_FILE" => css_ready_marker,
      "CSS_PID" => Process.pid.to_s,
      "HEALTH_BODY" => "primer-view-components",
      "INITIAL_HEALTH_BODY" => health_body.to_s,
      "INITIAL_HEALTH_CODE" => health_http_status.to_s,
      "HEALTH_STATUS" => health_status.to_s,
      "VITE_STATUS" => vite_status.to_s,
      "FLOCK_STATUS" => flock_status.to_s,
      "FLOCK_BUSY_ONCE" => flock_busy_once ? "1" : "0",
      "FLOCK_BUSY_MARKER" => File.join(@directory, "flock-busy"),
      "GIT_STATUS" => git_status.to_s,
      "DEV_STATUS" => dev_status.to_s,
      "START_HEALTHY" => start_healthy ? "1" : "0",
      "RELEASE" => release.to_s
    }
  end
end

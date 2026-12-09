# frozen_string_literal: true

require "fileutils"
require "minitest/autorun"
require "open3"
require "socket"
require "tmpdir"
require "timeout"

class WaitForLookbookAssetsTest < Minitest::Test
  SCRIPT = File.expand_path("../../../script/wait-for-lookbook-assets", __dir__)
  CSS_START_SCRIPT = File.expand_path("../../../demo/script/start-css", __dir__)

  def setup
    @directory = Dir.mktmpdir("lookbook-assets-test", File.expand_path("../../..", __dir__))
    FileUtils.mkdir_p(File.join(@directory, "bin"))
    FileUtils.mkdir_p(File.join(@directory, "demo", "app", "assets", "builds"))
    FileUtils.mkdir_p(File.join(@directory, "demo", "tmp", "pids"))
    @vite_marker = File.join(@directory, "vite-ready")
    @css_ready_marker = File.join(@directory, "demo", "tmp", "pids", "css-ready")
    File.write(File.join(@directory, "demo", "app", "assets", "builds", "application.css"), "stale css")

    curl = File.join(@directory, "bin", "curl")
    File.write(curl, <<~SH)
      #!/bin/sh
      if [ -e "$VITE_MARKER" ]; then exit 0; fi
      exit 7
    SH
    FileUtils.chmod(0o755, curl)
    npm = File.join(@directory, "bin", "npm")
    File.write(npm, <<~SH)
      #!/bin/sh
      printf '%s\\n' "$*" >> "$NPM_ARGS"
      if [ "${3:-}" = "--" ]; then exec sleep 60; fi
      if [ "$CSS_BUILD_FAIL" = "1" ]; then exit 31; fi
      if [ -n "$CSS_BUILD_RELEASE" ]; then
        touch "$CSS_BUILD_STARTED"
        while [ ! -e "$CSS_BUILD_RELEASE" ]; do sleep 0.05; done
      fi
      printf 'fresh css' > app/assets/builds/application.css
    SH
    FileUtils.chmod(0o755, npm)
  end

  def teardown
    FileUtils.remove_entry(@directory)
  end

  def test_waits_until_vite_and_the_css_build_are_ready
    environment = {
      "PATH" => "#{File.join(@directory, 'bin')}:#{ENV.fetch('PATH')}",
      "LOOKBOOK_ROOT" => @directory,
      "VITE_MARKER" => @vite_marker
    }
    pid = Process.spawn(environment, "bash", SCRIPT, chdir: @directory, out: File::NULL, err: File::NULL)

    sleep 0.3
    assert_process_running(pid)

    FileUtils.touch @vite_marker
    sleep 0.3
    assert_process_running(pid)

    File.write(@css_ready_marker, "#{Process.pid}\n")
    status = Timeout.timeout(10) { Process.wait2(pid).last }

    assert status.success?
  ensure
    stop_process(pid)
  end

  def test_css_readiness_tracks_watcher_across_stop_and_restart
    environment = css_start_environment
    pid = start_css(environment)

    Timeout.timeout(10) { sleep 0.1 until File.exist?(@css_ready_marker) }

    assert_equal "fresh css", File.read(File.join(@directory, "demo", "app", "assets", "builds", "application.css"))
    Process.kill("INT", pid)
    assert_equal 130, Timeout.timeout(10) { Process.wait2(pid).last.exitstatus }
    refute_path_exists @css_ready_marker

    File.write(@css_ready_marker, "#{Process.pid}\n")
    environment["CSS_BUILD_STARTED"] = File.join(@directory, "build-started")
    environment["CSS_BUILD_RELEASE"] = File.join(@directory, "build-release")
    pid = start_css(environment)
    Timeout.timeout(10) { sleep 0.05 until File.exist?(environment.fetch("CSS_BUILD_STARTED")) }

    refute_path_exists @css_ready_marker
    FileUtils.touch(environment.fetch("CSS_BUILD_RELEASE"))
    Timeout.timeout(10) { sleep 0.05 until File.exist?(@css_ready_marker) }
    assert_equal "#{pid}\n", File.read(@css_ready_marker)
  ensure
    stop_process(pid)
  end

  def test_rejects_css_marker_after_forced_stop
    pid = start_css(css_start_environment)
    Timeout.timeout(10) { sleep 0.05 until File.exist?(@css_ready_marker) }
    Process.kill("KILL", -pid)
    Timeout.timeout(10) { Process.wait(pid) }
    pid = nil
    FileUtils.touch @vite_marker

    _stdout, stderr, status = Open3.capture3(
      css_start_environment.merge("LOOKBOOK_ROOT" => @directory, "VITE_MARKER" => @vite_marker),
      "bash", SCRIPT, "1", chdir: @directory
    )

    assert_path_exists @css_ready_marker
    refute status.success?
    assert_includes stderr, "Timed out waiting for Lookbook assets to become ready."
  ensure
    stop_process(pid)
  end

  def test_probes_vite_over_ipv6
    server = TCPServer.new("::1", 0)
    port = server.addr[1]
    listener = Thread.new do
      connection = server.accept
      request = connection.gets
      while (line = connection.gets)
        break if line == "\r\n"
      end
      connection.write("HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
      request
    ensure
      connection&.close
    end
    File.write(@css_ready_marker, "#{Process.pid}\n")
    library = File.expand_path("../../../script/lib/lookbook.sh", __dir__)
    File.write(File.join(@directory, "lookbook.sh"), File.read(library).sub(":3036/", ":#{port}/"))

    _stdout, stderr, status = Open3.capture3(
      { "LOOKBOOK_ROOT" => @directory, "NO_PROXY" => "localhost", "no_proxy" => "localhost" },
      "bash", "-c", "source ./lookbook.sh; lookbook_assets_ready", chdir: @directory
    )

    assert status.success?, stderr
    assert_equal "GET /vite-dev/@vite/client HTTP/1.1\r\n", listener.value
  rescue Errno::EADDRNOTAVAIL, Errno::EAFNOSUPPORT
    skip "IPv6 loopback is not available"
  ensure
    listener&.kill
    listener&.join
    server&.close
  end

  def test_fails_when_assets_do_not_become_ready
    environment = {
      "PATH" => "#{File.join(@directory, 'bin')}:#{ENV.fetch('PATH')}",
      "LOOKBOOK_ROOT" => @directory,
      "VITE_MARKER" => @vite_marker
    }

    _stdout, stderr, status = Open3.capture3(environment, "bash", SCRIPT, "1", chdir: @directory)

    refute status.success?
    assert_includes stderr, "Timed out waiting for Lookbook assets to become ready."
  end

  def test_css_start_does_not_mark_ready_when_the_initial_build_fails
    environment = css_start_environment.merge("CSS_BUILD_FAIL" => "1")
    pid = Process.spawn(environment, "bash", CSS_START_SCRIPT, chdir: File.join(@directory, "demo"), out: File::NULL, err: File::NULL)
    status = Timeout.timeout(10) { Process.wait2(pid).last }

    assert_equal 31, status.exitstatus
    refute_path_exists @css_ready_marker
  ensure
    stop_process(pid)
  end

  def test_css_start_keeps_the_watch_only_behavior_outside_devcontainers
    environment = css_start_environment
    environment["PRIMER_DEV_CONTAINER"] = nil
    environment["NPM_ARGS"] = File.join(@directory, "npm-args")
    pid = Process.spawn(environment, "bash", CSS_START_SCRIPT, chdir: File.join(@directory, "demo"), out: File::NULL, err: File::NULL)

    sleep 0.3

    assert_process_running(pid)
    refute_path_exists @css_ready_marker
    assert_equal "run build:css -- --watch\n", File.read(environment.fetch("NPM_ARGS"))
  ensure
    stop_process(pid)
  end

  private

  def start_css(environment)
    Process.spawn(
      environment, "bash", CSS_START_SCRIPT, chdir: File.join(@directory, "demo"),
      out: File::NULL, err: File::NULL, pgroup: true
    )
  end

  def css_start_environment
    {
      "PATH" => "#{File.join(@directory, 'bin')}:#{ENV.fetch('PATH')}",
      "CSS_BUILD_FAIL" => "0",
      "NPM_ARGS" => File.join(@directory, "npm-args"),
      "PRIMER_DEV_CONTAINER" => "true",
      "CI" => nil
    }
  end

  def assert_process_running(pid)
    assert_nil Process.waitpid(pid, Process::WNOHANG), "the readiness gate exited too early"
  end

  def stop_process(pid)
    return unless pid

    begin
      Process.kill("TERM", pid)
      Process.wait(pid)
    rescue Errno::ECHILD, Errno::ESRCH
      nil
    end
  end
end

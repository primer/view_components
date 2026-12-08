# frozen_string_literal: true

require "fileutils"
require "minitest/autorun"
require "open3"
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

    FileUtils.touch @css_ready_marker
    status = Timeout.timeout(10) { Process.wait2(pid).last }

    assert status.success?
  ensure
    stop_process(pid)
  end

  def test_css_start_marks_ready_after_the_initial_build
    environment = css_start_environment
    pid = Process.spawn(environment, "bash", CSS_START_SCRIPT, chdir: File.join(@directory, "demo"), out: File::NULL, err: File::NULL)

    Timeout.timeout(10) { sleep 0.1 until File.exist?(@css_ready_marker) }

    assert_equal "fresh css", File.read(File.join(@directory, "demo", "app", "assets", "builds", "application.css"))
  ensure
    stop_process(pid)
  end

  def test_fails_when_assets_do_not_become_ready
    environment = {
      "PATH" => "#{File.join(@directory, 'bin')}:#{ENV.fetch('PATH')}",
      "LOOKBOOK_ROOT" => @directory,
      "VITE_MARKER" => @vite_marker
    }

    _stdout, stderr, status = Open3.capture3(environment, "bash", SCRIPT, "1", chdir: @directory)

    refute status.success?
    assert_includes stderr, "Timed out waiting for Lookbook assets."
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
    environment.delete("PRIMER_DEV_CONTAINER")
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

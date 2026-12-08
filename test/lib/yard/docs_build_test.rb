# frozen_string_literal: true

require "open3"
require "rbconfig"
require "test_helper"

class YardDocsBuildTest < Minitest::Test
  def test_boots_with_capture_compatibility_requested
    environment = File.expand_path("../../../demo/config/environment", __dir__)
    output, status = Open3.capture2e(
      { "RAILS_ENV" => "test", "VC_COMPAT_PATCH_ENABLED" => "true" },
      RbConfig.ruby,
      "-e",
      "require ARGV.fetch(0)",
      environment
    )

    assert status.success?, output
  end
end

# frozen_string_literal: true

require "test_helper"

class HealthControllerTest < ActionDispatch::IntegrationTest
  def test_identifies_the_demo_application
    get "/healthz"

    assert_response :success
    assert_empty response.body
  end

  def test_exposes_an_application_specific_readiness_endpoint
    get "/healthz/primer-view-components"

    assert_response :success
    assert_equal "primer-view-components", response.body
  end
end

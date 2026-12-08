# frozen_string_literal: true

# :nodoc:
class HealthController < ApplicationController
  def index
    head :ok
  end

  def readiness
    render plain: "primer-view-components"
  end
end

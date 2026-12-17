# frozen_string_literal: true

require "system/test_case"

module Alpha
  class IntegrationToggleSwitchTest < System::TestCase
    def setup
      Primer::ViewComponents::ToggleSwitchController.last_request = nil
    end

    def test_click
      visit_preview(:default)

      refute_selector(".ToggleSwitch--checked")
      find("toggle-switch").click
      assert_selector(".ToggleSwitch--checked")
    end

    def test_click_disabled
      visit_preview(:disabled)

      refute_selector(".ToggleSwitch--checked")
      find("toggle-switch").click
      wait_for_spinner
      refute_selector(".ToggleSwitch--checked")
    end

    def test_click_checked_disabled
      visit_preview(:checked_disabled)

      assert_selector(".ToggleSwitch--checked")
      assert_selector(".ToggleSwitch--disabled")
      find("toggle-switch").click
      wait_for_spinner
      assert_selector(".ToggleSwitch--checked")
    end

    def test_submits_correct_value_when_off
      visit_preview(:default)

      refute_selector(".ToggleSwitch--checked")
      find("toggle-switch").click
      assert_selector(".ToggleSwitch--checked")

      wait_for_request

      assert_equal "1", Primer::ViewComponents::ToggleSwitchController.last_request.params[:value]
    end

    def test_submits_correct_value_when_on
      visit_preview(:checked)

      assert_selector(".ToggleSwitch--checked")
      find("toggle-switch").click
      wait_for_spinner
      refute_selector(".ToggleSwitch--checked")

      wait_for_request

      assert_equal "0", Primer::ViewComponents::ToggleSwitchController.last_request.params[:value]
    end

    def test_csrf_token
      visit_preview(:with_csrf_token)

      refute_selector(".ToggleSwitch--checked")
      find("toggle-switch").click
      assert_selector(".ToggleSwitch--checked")
    end

    def test_bad_csrf_token
      visit_preview(:with_bad_csrf_token)

      refute_selector(".ToggleSwitch--checked")
      find("toggle-switch").click
      assert_selector("[data-target='toggle-switch.errorIcon']")
    end

    def test_fetch_made_with_correct_headers
      visit_preview(:default)

      refute_selector(".ToggleSwitch--checked")
      find("toggle-switch").click
      assert_selector(".ToggleSwitch--checked")

      wait_for_request

      assert_equal "XMLHttpRequest", Primer::ViewComponents::ToggleSwitchController.last_request.headers["HTTP_REQUESTED_WITH"]
    end

    def test_fetch_made_with_turbo
      visit_preview(:with_turbo)

      refute_selector(".ToggleSwitch--checked")
      find("toggle-switch").click
      assert_selector(".ToggleSwitch--checked")

      wait_for_request

      assert_equal "text/vnd.turbo-stream.html", Primer::ViewComponents::ToggleSwitchController.last_request.headers["HTTP_ACCEPT"]
    end

    def test_fetch_made_without_turbo
      visit_preview(:default)

      refute_selector(".ToggleSwitch--checked")
      find("toggle-switch").click
      assert_selector(".ToggleSwitch--checked")

      wait_for_request

      assert_equal "*/*", Primer::ViewComponents::ToggleSwitchController.last_request.headers["HTTP_ACCEPT"]
    end

    def test_switch_does_not_move_when_loading_spinner_is_shown
      visit_preview(:small)

      before_top = track_top

      # Show the spinner the same way setLoadingState() does, without racing the request.
      unhide(find("[data-target='toggle-switch.loadingSpinner']", visible: :hidden))
      assert_selector("[data-target='toggle-switch.loadingSpinner']")

      assert_in_delta before_top, track_top, 0.5
    end

    def test_switch_does_not_move_when_error_icon_is_shown
      visit_preview(:small)

      before_top = track_top

      # Show the error icon the same way setErrorState() does.
      unhide(find("[data-target='toggle-switch.errorIcon']", visible: :hidden))
      assert_selector("[data-target='toggle-switch.errorIcon']")

      assert_in_delta before_top, track_top, 0.5
    end

    def test_loading_spinner_is_centered_in_the_status_icon_slot
      visit_preview(:small)

      unhide(find("[data-target='toggle-switch.loadingSpinner']", visible: :hidden))
      assert_selector("[data-target='toggle-switch.loadingSpinner']")

      assert_in_delta vertical_center(find("[data-target='toggle-switch.loadingSpinner'] svg")),
                      vertical_center(find(".ToggleSwitch-statusIcon")),
                      0.5
    end

    def test_status_icons_are_vertically_centered_on_the_track
      [:default, :small].each do |size|
        { "[data-target='toggle-switch.loadingSpinner']" => "[data-target='toggle-switch.loadingSpinner'] svg",
          "[data-target='toggle-switch.errorIcon']" => "[data-target='toggle-switch.errorIcon']" }.each do |target, icon|
          visit_preview(size)

          unhide(find(target, visible: :hidden))
          assert_selector(icon)

          assert_in_delta vertical_center(find(".ToggleSwitch-track")),
                          vertical_center(find(icon)),
                          0.1,
                          "#{icon} is not centered on the track in the #{size} preview"
        end
      end
    end

    private

    # The status icons are hidden with the `hidden` attribute. `hidden` is an HTMLElement IDL
    # property, so `el.hidden = false` silently does nothing on the error icon's <svg>. The
    # component removes the attribute, so do the same here.
    def unhide(element)
      execute_script("arguments[0].removeAttribute('hidden');", element)
    end

    def track_top
      evaluate_script("arguments[0].getBoundingClientRect().top;", find(".ToggleSwitch-track"))
    end

    def vertical_center(element)
      evaluate_script(
        "(function (r) { return r.top + r.height / 2; })(arguments[0].getBoundingClientRect());",
        element
      )
    end

    def wait_for_spinner
      refute_selector("[data-target='toggle-switch.loadingSpinner']")
    end

    # Toggle switches switch immediately for a11y reasons, i.e. they do not wait for the
    # request to finish before toggling. We used to wait for the request by asserting the
    # checked state, but that doesn't work anymore. This method waits for the request by
    # examining ToggleSwitchController.last_request.
    def wait_for_request
      count = 0

      loop do
        break if Primer::ViewComponents::ToggleSwitchController.last_request

        count += 1
        break if count >= 5

        sleep 1
      end
    end
  end
end

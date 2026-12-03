# frozen_string_literal: true

require "system/test_case"

class IntegrationBetaRelativeTimeTest < System::TestCase
  TODAY = "2026-11-03T15:04:00Z"

  def test_renders_component
    visit_preview(:default)

    assert_selector("relative-time")
  end

  def test_renders_compact_absolute_time
    assert_preview_text("today at 3:04 PM", datetime: "2026-11-03T15:04")
    assert_selector("relative-time[title='Nov 3, 2026, 15:04 UTC']")
    assert_preview_text("Nov 2, 2026", datetime: "2026-11-03T01:04:00+10:00")
  end

  def test_compact_preset_does_not_force_absolute_output
    assert_preview_text("1 hour ago", datetime: TODAY, threshold: "P30D")
  end

  def test_compact_preset_preserves_elapsed_output
    assert_preview_text("1h", datetime: TODAY, format: :elapsed)
  end

  private

  def assert_preview_text(expected, **params)
    browser_page = page.driver.current_page
    script_id = browser_page.evaluate_on_new_document(<<~JS)
      Date.now = () => Date.parse("2026-11-03T16:04:00Z");
    JS

    visit_preview(:compact_absolute, params)
    text = find("relative-time[absolute-format='compact']").evaluate_script("this.shadowRoot.textContent")
    assert_equal expected, text
  ensure
    browser_page.remove_script_on_new_document(script_id) if script_id
  end
end

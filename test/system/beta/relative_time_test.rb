# frozen_string_literal: true

require "uri"
require "system/test_case"

class IntegrationBetaRelativeTimeTest < System::TestCase
  def test_renders_component
    visit_preview(:default)

    assert_selector("relative-time")
  end

  def test_renders_compact_absolute_time
    datetime = (Time.now.utc - 1.minute).change(sec: 0)
    datetime_input = datetime.strftime("%Y-%m-%dT%H:%M")
    visit_preview(:compact_absolute, datetime: datetime_input)
    actual_input = URI.decode_www_form(URI.parse(page.current_url).query).to_h.fetch("datetime")
    assert_equal datetime_input, actual_input

    expected =
      if Time.now.utc.to_date == datetime.to_date
        "today at #{datetime.strftime("%-l:%M %p")}"
      else
        datetime.strftime("%b %-d, %Y")
      end
    text = find("relative-time[absolute-format='compact']").evaluate_script("this.shadowRoot.textContent")
    assert_equal expected, text
    assert_selector("relative-time[title='#{datetime.strftime("%b %-d, %Y, %H:%M UTC")}']")
    assert_preview_text("Nov 2, 2026", datetime: "2026-11-03T01:04:00+10:00")
  end

  def test_compact_preset_does_not_force_absolute_output
    assert_preview_text("1 hour ago", datetime: one_hour_ago.iso8601, threshold: "P30D")
  end

  def test_compact_preset_preserves_elapsed_output
    assert_preview_text("1h", datetime: one_hour_ago.iso8601, format: :elapsed)
  end

  private

  def assert_preview_text(expected, **params)
    visit_preview(:compact_absolute, params)
    text = find("relative-time[absolute-format='compact']").evaluate_script("this.shadowRoot.textContent")
    assert_equal expected, text
  end

  def one_hour_ago
    Time.now.utc.change(sec: 0) - 1.hour
  end
end

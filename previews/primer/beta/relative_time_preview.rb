# frozen_string_literal: true

# Setup Playground to use all available component props
# Setup Features to use individual component props and combinations

module Primer
  module Beta
    # @label RelativeTime
    class RelativeTimePreview < ViewComponent::Preview
      # @label Playground
      # @param datetime datetime-local
      # @param tense [Symbol] select [~, auto, past, future]
      # @param prefix [String] text
      # @param second [Symbol] select [~, numeric, two_digit]
      # @param minute [Symbol] select [~, numeric, two_digit]
      # @param hour [Symbol] select [~, numeric, two_digit]
      # @param weekday [Symbol] select [~, long, short, narrow]
      # @param day [Symbol] select [~, numeric, two_digit]
      # @param month [Symbol] select [~, numeric, two_digit, short, long, narrow]
      # @param year [Symbol] select [~, numeric, two_digit]
      # @param time_zone_name [Symbol] select [~, long, short, short_offset, long_offset, short_generic, long_generic]
      # @param precision [Symbol] select [~, second, minute, hour, day, month, year]
      # @param format [Symbol] select [~, auto, micro, elapsed]
      # @param absolute_format [Symbol] select [~, compact]
      # @param format_style [Symbol] select [~, long, short, narrow]
      # @param lang [String] text
      # @param title [String] text
      def playground(
        tense: nil,
        prefix: nil,
        second: nil,
        minute: nil,
        hour: nil,
        weekday: nil,
        day: nil,
        month: nil,
        year: nil,
        time_zone_name: nil,
        threshold: nil,
        precision: nil,
        format: nil,
        absolute_format: nil,
        format_style: nil,
        datetime: Time.utc(2020, 1, 1, 0, 0, 0),
        lang: nil,
        title: nil,
        no_title: true
      )
        render(Primer::Beta::RelativeTime.new(
                 tense: tense,
                 prefix: prefix,
                 second: second,
                 minute: minute,
                 hour: hour,
                 weekday: weekday,
                 day: day,
                 month: month,
                 year: year,
                 time_zone_name: time_zone_name,
                 threshold: threshold,
                 precision: precision,
                 format: format,
                 absolute_format: absolute_format.presence&.to_sym,
                 format_style: format_style,
                 datetime: datetime,
                 lang: lang,
                 title: title,
                 no_title: no_title
               ))
      end

      # @label Compact Absolute Time
      # @param datetime datetime-local
      # @param threshold [String] text
      # @param format [Symbol] select [auto, micro, elapsed]
      def compact_absolute(datetime: Time.now.utc.change(hour: 15, min: 4), threshold: "PT0S", format: :auto)
        datetime = Time.find_zone!("UTC").iso8601(datetime) if datetime.is_a?(String)

        render(Primer::Beta::RelativeTime.new(
                 datetime: datetime,
                 absolute_format: :compact,
                 threshold: threshold,
                 format: format.to_sym,
                 precision: :hour,
                 lang: "en-US",
                 time_zone: "UTC",
                 hour_cycle: :h23
               ))
      end

      # @label Default
      # @param datetime datetime-local
      # @param tense [Symbol] select [~, auto, past, future]
      # @param prefix [String] text
      # @param second [Symbol] select [~, numeric, two_digit]
      # @param minute [Symbol] select [~, numeric, two_digit]
      # @param hour [Symbol] select [~, numeric, two_digit]
      # @param weekday [Symbol] select [~, long, short, narrow]
      # @param day [Symbol] select [~, numeric, two_digit]
      # @param month [Symbol] select [~, numeric, two_digit, short, long, narrow]
      # @param year [Symbol] select [~, numeric, two_digit]
      # @param time_zone_name [Symbol] select [~, long, short, short_offset, long_offset, short_generic, long_generic]
      # @param precision [Symbol] select [~, second, minute, hour, day, month, year]
      # @param format [Symbol] select [~, auto, micro, elapsed]
      # @param format_style [Symbol] select [~, long, short, narrow]
      # @param lang [String] text
      # @param title [String] text
      def default(
        tense: nil,
        prefix: nil,
        second: nil,
        minute: nil,
        hour: nil,
        weekday: nil,
        day: nil,
        month: nil,
        year: nil,
        time_zone_name: nil,
        threshold: nil,
        precision: nil,
        format: nil,
        format_style: nil,
        datetime: Time.now.utc,
        lang: nil,
        title: nil,
        no_title: true
      )
        render(Primer::Beta::RelativeTime.new(
                 tense: tense,
                 prefix: prefix,
                 second: second,
                 minute: minute,
                 hour: hour,
                 weekday: weekday,
                 day: day,
                 month: month,
                 year: year,
                 time_zone_name: time_zone_name,
                 threshold: threshold,
                 precision: precision,
                 format: format,
                 format_style: format_style,
                 datetime: datetime,
                 lang: lang,
                 title: title,
                 no_title: no_title
               ))
      end

      # @label Micro Format
      # @param datetime datetime-local
      # @param tense [Symbol] select [~, auto, past, future]
      # @param prefix [String] text
      # @param second [Symbol] select [~, numeric, two_digit]
      # @param minute [Symbol] select [~, numeric, two_digit]
      # @param hour [Symbol] select [~, numeric, two_digit]
      # @param weekday [Symbol] select [~, long, short, narrow]
      # @param day [Symbol] select [~, numeric, two_digit]
      # @param month [Symbol] select [~, numeric, two_digit, short, long, narrow]
      # @param year [Symbol] select [~, numeric, two_digit]
      # @param time_zone_name [Symbol] select [~, long, short, short_offset, long_offset, short_generic, long_generic]
      # @param precision [Symbol] select [~, second, minute, hour, day, month, year]
      # @param format_style [Symbol] select [~, long, short, narrow]
      # @param lang [String] text
      # @param title [String] text
      def micro_format(
        tense: nil,
        prefix: nil,
        second: nil,
        minute: nil,
        hour: nil,
        weekday: nil,
        day: nil,
        month: nil,
        year: nil,
        time_zone_name: nil,
        threshold: nil,
        precision: nil,
        format_style: nil,
        datetime: Time.now.iso8601,
        lang: nil,
        title: nil,
        no_title: true
      )
        render(Primer::Beta::RelativeTime.new(
                 tense: tense,
                 prefix: prefix,
                 second: second,
                 minute: minute,
                 hour: hour,
                 weekday: weekday,
                 day: day,
                 month: month,
                 year: year,
                 time_zone_name: time_zone_name,
                 threshold: threshold,
                 precision: precision,
                 format: :micro,
                 format_style: format_style,
                 datetime: datetime,
                 lang: lang,
                 title: title,
                 no_title: no_title
               ))
      end

      # @label Recent Time
      # @param datetime datetime-local
      # @param tense [Symbol] select [~, auto, past, future]
      # @param prefix [String] text
      # @param second [Symbol] select [~, numeric, two_digit]
      # @param minute [Symbol] select [~, numeric, two_digit]
      # @param hour [Symbol] select [~, numeric, two_digit]
      # @param weekday [Symbol] select [~, long, short, narrow]
      # @param day [Symbol] select [~, numeric, two_digit]
      # @param month [Symbol] select [~, numeric, two_digit, short, long, narrow]
      # @param year [Symbol] select [~, numeric, two_digit]
      # @param time_zone_name [Symbol] select [~, long, short, short_offset, long_offset, short_generic, long_generic]
      # @param precision [Symbol] select [~, second, minute, hour, day, month, year]
      # @param format [Symbol] select [~, auto, micro, elapsed]
      # @param format_style [Symbol] select [~, long, short, narrow]
      # @param lang [String] text
      # @param title [String] text
      def recent_time(
        tense: nil,
        prefix: nil,
        second: nil,
        minute: nil,
        hour: nil,
        weekday: nil,
        day: nil,
        month: nil,
        year: nil,
        time_zone_name: nil,
        threshold: nil,
        precision: nil,
        format: nil,
        format_style: nil,
        datetime: Time.now.iso8601,
        lang: nil,
        title: nil,
        no_title: true
      )
        render(Primer::Beta::RelativeTime.new(
                 tense: tense,
                 prefix: prefix,
                 second: second,
                 minute: minute,
                 hour: hour,
                 weekday: weekday,
                 day: day,
                 month: month,
                 year: year,
                 time_zone_name: time_zone_name,
                 threshold: threshold,
                 precision: precision,
                 format: format,
                 format_style: format_style,
                 datetime: datetime,
                 lang: lang,
                 title: title,
                 no_title: no_title
               ))
      end

      # @label Count Down Timer
      # @param datetime datetime-local
      # @param tense [Symbol] select [~, auto, past, future]
      # @param prefix [String] text
      # @param second [Symbol] select [~, numeric, two_digit]
      # @param minute [Symbol] select [~, numeric, two_digit]
      # @param hour [Symbol] select [~, numeric, two_digit]
      # @param weekday [Symbol] select [~, long, short, narrow]
      # @param year [Symbol] select [~, numeric, two_digit]
      # @param time_zone_name [Symbol] select [~, long, short, short_offset, long_offset, short_generic, long_generic]
      # @param precision [Symbol] select [~, second, minute, hour, day, month, year]
      # @param format_style [Symbol] select [~, long, short, narrow]
      # @param lang [String] text
      # @param title [String] text
      def count_down_timer(
        tense: nil,
        prefix: nil,
        second: nil,
        minute: nil,
        hour: nil,
        weekday: nil,
        year: nil,
        time_zone_name: nil,
        threshold: nil,
        precision: nil,
        format_style: nil,
        datetime: Time.utc(2038, 1, 19, 0o3, 14, 8),
        lang: nil,
        title: nil,
        no_title: true
      )
        render(Primer::Beta::RelativeTime.new(
                 tense: tense,
                 prefix: prefix,
                 second: second,
                 minute: minute,
                 hour: hour,
                 weekday: weekday,
                 year: year,
                 time_zone_name: time_zone_name,
                 threshold: threshold,
                 precision: precision,
                 format: :elapsed,
                 format_style: format_style,
                 datetime: datetime,
                 lang: lang,
                 title: title,
                 no_title: no_title
               ))
      end

      # @label No Title Attribute
      # @snapshot
      def no_title_attribute
        render(Primer::Beta::RelativeTime.new(datetime: Time.utc(2020, 1, 1, 0, 0, 0), no_title: true))
      end

      # @label Link With Tooltip
      # @snapshot
      def link_with_tooltip
        render_with_template
      end
    end
  end
end

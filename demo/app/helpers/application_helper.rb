# frozen_string_literal: true

# no doc
module ApplicationHelper
  PREVIEW_ID_REFERENCES = %w[
    for form list headers itemref popovertarget commandfor interestfor anchor
    aria-activedescendant aria-controls aria-describedby aria-details aria-errormessage
    aria-flowto aria-labelledby aria-owns
    data-close-dialog-id data-for data-labelled-by data-list-id data-show-dialog-id data-submit-dialog-id
    data-preview-ids
  ].freeze

  def color_themes
    %w[
      light
      light_colorblind
      light_high_contrast
      dark
      dark_dimmed
      dark_high_contrast
      dark_colorblind
    ]
  end

  def color_theme_attributes(theme = "light")
    theme = color_themes.include?(theme) ? theme : "light"
    mode = theme.include?("dark") ? "dark" : "light"

    attributes = {
      "data-color-mode": mode,
      "data-#{mode}-theme": theme
    }

    tag_attributes(attributes)
  end

  def preview_for_theme(content, theme)
    fragment = Nokogiri::HTML5.fragment(ERB::Util.html_escape(content), parse_noscript_content_as_text: true)
    ids = fragment.css("[id]").to_h { |element| [element["id"], "#{theme}-#{element['id']}"] }
    return content if ids.empty?

    # Prefix rather than suffix: components also derive IDs such as "#{input.id}-clear".
    fragment.css("*").each do |element|
      element.attribute_nodes.each do |attribute|
        case attribute.name
        when "id"
          attribute.value = ids.fetch(attribute.value)
        when "href"
          id = attribute.value.delete_prefix("#")
          attribute.value = "##{ids[id]}" if attribute.value.start_with?("#") && ids.key?(id)
        when *PREVIEW_ID_REFERENCES
          attribute.value = attribute.value.gsub(/\S+/) { |id| ids.fetch(id, id) }
        end
      end
    end

    fragment.to_html(preserve_newline: true).html_safe # rubocop:disable Rails/OutputSafety
  end

  def tag_attributes(hash)
    parts = hash.map do |key, value|
      safe_join([key, "=", value])
    end

    safe_join(parts, " ")
  end
end

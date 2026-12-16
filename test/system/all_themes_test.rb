# frozen_string_literal: true

require "system/test_case"

# All themes repeats each preview once per theme. These checks keep each copy's ID references in its own theme.
class AllThemesTest < System::TestCase
  def test_each_theme_names_describes_and_activates_its_own_checkbox
    visit_all_themes(Primer::Alpha::CheckBox, :with_caption)

    references = evaluate_script(<<~JS)
      Array.from(document.querySelectorAll(".preview-wrap"), wrap => {
        const input = wrap.querySelector("input[type=checkbox]")
        const [label] = input.labels
        const description = document.getElementById(input.getAttribute("aria-describedby"))
        return [input.labels.length, wrap.contains(label) && label.textContent.trim(), wrap.contains(description) && description.textContent.trim()]
      })
    JS
    assert_equal [[1, "Jean-Luc Picard", "With a caption"]] * 7, references

    all(".preview-wrap").each do |theme|
      theme.find("label", text: "Jean-Luc Picard").click
      assert_predicate theme.find("input[type=checkbox]"), :checked?
      assert_selector "input:checked", count: 1

      theme.find("label", text: "Jean-Luc Picard").click
      assert_no_selector "input:checked"
    end
  end

  def test_a_dialog_and_its_preview_script_use_the_invoking_theme
    visit_all_themes(Primer::Alpha::Tooltip, :tooltip_with_dialog_moving_focus_to_input)

    theme = all(".preview-wrap")[1]
    theme.find_button("Focus input").click
    theme.find("dialog[open]").find_button("Yes", exact: true).click

    assert_no_selector "dialog[open]"
    assert evaluate_script(<<~JS)
      document.activeElement.matches("input[type=text]") && document.querySelectorAll(".preview-wrap")[1].contains(document.activeElement)
    JS
  end

  def test_multiple_descriptions_resolve_in_the_same_theme
    visit_all_themes(Primer::Alpha::FormControl, :playground)

    descriptions = evaluate_script(<<~JS)
      Array.from(document.querySelectorAll(".preview-wrap"), wrap => {
        const ids = wrap.querySelector("input[type=text]").getAttribute("aria-describedby").split(" ")
        return ids.map(id => document.getElementById(id)).map(element => wrap.contains(element) && element.textContent.trim())
      })
    JS
    assert_equal [["Something went wrong", "May the force be with you"]] * 7, descriptions
  end

  def test_each_svg_use_references_a_symbol_in_its_theme
    visit_all_themes(Primer::Alpha::OcticonSymbols, :default)

    local_symbols = evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("svg use"), use => {
        const symbol = document.getElementById(use.getAttribute("href").slice(1))
        return use.closest(".preview-wrap").contains(symbol)
      })
    JS
    assert_equal [true] * 7, local_symbols
  end

  def test_deferred_menu_content_uses_the_invoking_theme
    theme = open_deferred_menu(:with_deferred_content)

    theme.find("[role=menuitem]", text: "Show dialog").click
    theme.assert_selector "dialog[open]", text: "Confirm deletion"
    theme.assert_no_selector "[role=menuitem]"
  end

  def test_preloaded_deferred_menu_content_uses_the_invoking_theme
    theme = open_deferred_menu(:with_deferred_preloaded_content)

    theme.find("[role=menuitem]", text: "Quote reply").click
    theme.assert_no_selector "[role=menuitem]"
  end

  def test_an_enabled_item_alerts_from_its_theme
    theme = open_actions_menu

    accept_alert("Foo") { theme.find("[role=menuitem]", text: "Alert").click }
  end

  def test_a_disabled_item_does_not_alert_from_its_theme
    theme = open_actions_menu(disable_items: true)

    assert_raises(Capybara::ModalNotFound) do
      accept_alert(wait: 1) { theme.find("[role=menuitem]", text: "Alert").click }
    end
  end

  def test_a_country_choice_updates_the_region_in_its_theme
    visit_all_themes("forms", :multi_input_form)

    theme = all(".preview-wrap")[1]
    theme.find("label", text: "Canada").click

    theme.assert_selector "input[name=country][value=CA]:checked"
    theme.assert_selector "select[data-name=provinces]"
    theme.assert_no_selector "select[data-name=states]"
    assert_selector "input[name=country]:checked", count: 1
    assert_selector "select[data-name=provinces]", count: 1
    assert_selector "select[data-name=states]", count: 6
  end

  def test_an_overlay_opens_and_closes_the_dialog_in_its_theme
    visit_all_themes(Primer::Alpha::Dialog, :dialog_inside_overlay)

    theme = all(".preview-wrap")[1]
    theme.find_button("Show overlay").click
    theme.assert_selector "dialog[open]"
    assert_selector "dialog[open]", count: 1

    theme.find("dialog[open]").find_button("Cancel").click
    assert_no_selector "dialog[open]"
  end

  def test_a_details_toggle_announces_in_its_theme
    visit_all_themes(Primer::Beta::Button, :summary_as_button)

    theme = all(".preview-wrap")[1]
    theme.find("summary").click

    theme.assert_selector "[role=status]", text: "A wrapping `details` tag", visible: :all
    assert_selector "[role=status]", text: "A wrapping `details` tag", count: 1, visible: :all
  end

  def test_a_relative_time_update_changes_the_tooltip_in_its_theme
    visit_all_themes(Primer::Beta::RelativeTime, :link_with_tooltip)

    execute_script(%(document.querySelectorAll(".preview-wrap relative-time")[1].setAttribute("datetime", "2021-06-15T12:00:00Z")))

    all(".preview-wrap")[1].assert_selector "tool-tip", text: "2021", visible: :all
    assert_selector "tool-tip", text: "2021", count: 1, visible: :all
  end

  def test_an_individual_theme_keeps_the_original_ids
    visit("/rails/view_components/primer/alpha/check_box/with_caption?theme=dark")

    assert_selector "html[data-dark-theme='dark']"
    assert_selector ".preview-wrap", count: 1
    assert_selector "input#my-check-box1[type=checkbox]"
  end

  private

  # Pass a component class, or a preview path such as "forms" for previews without one.
  def visit_all_themes(preview, scenario, **params)
    component = preview if preview.is_a?(Class)
    path = component ? component.name.delete_prefix("Primer::").underscore : preview
    visit("/rails/view_components/primer/#{path}/#{scenario}?#{params.merge(theme: :all).to_query}")
    assert_selector ".preview-wrap", count: 7

    @axe_rules_to_skip = Primer::Accessibility.axe_rules_to_skip(component: component, scenario_name: scenario, flatten: true)
    assert_accessible(excludes: @axe_rules_to_skip)
  end

  def open_actions_menu(**params)
    visit_all_themes(Primer::Alpha::ActionMenu, :with_actions, **params)
    theme = all(".preview-wrap")[1]
    theme.find("button[aria-controls]").click
    theme
  end

  def open_deferred_menu(scenario)
    visit_all_themes(Primer::Alpha::ActionMenu, scenario)
    theme = all(".preview-wrap")[1]

    theme.find("button[aria-controls]").click
    theme.assert_selector "[role=menuitem]", text: "Quote reply"
    assert_accessible(excludes: @axe_rules_to_skip)

    references = evaluate_script(<<~JS)
      (() => {
        const wrap = document.querySelectorAll(".preview-wrap")[1]
        const button = wrap.querySelector("button[aria-controls]")
        const list = document.getElementById(button.getAttribute("aria-controls"))
        const label = document.getElementById(list.getAttribute("aria-labelledby"))
        return [wrap.contains(list) && list.querySelector("[role=menuitem]") !== null, label === button]
      })()
    JS
    assert_equal [true, true], references, "#{scenario} menu references"

    theme
  end
end

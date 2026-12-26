# frozen_string_literal: true

require "system/test_case"

module Alpha
  class IntegrationActionMenuTest < System::TestCase
    include Primer::ClipboardTestHelpers
    include Primer::JsTestHelpers
    include Primer::KeyboardTestHelpers

    ###### HELPER METHODS ######

    def click_on_invoker_button(expect_to_open: true)
      attempts = 0
      max_attempts = 3

      begin
        attempts += 1

        find("action-menu button[aria-controls]").click

        if expect_to_open
          assert_selector "anchored-position:popover-open"
        end

        STDERR.puts "Succeeded" if attempts > 1
      rescue Minitest::Assertion => e
        raise e if attempts >= max_attempts
        STDERR.puts "Menu failed to open, retrying (attempt #{attempts} of #{max_attempts})"
        retry
      end
    end

    def click_on_item(idx)
      items = find_all("action-menu ul li")
      items[idx - 1].click
    end

    def click_on_item_by_id(id)
      find("li[data-item-id='#{id}']").click
    end

    def click_on_first_item
      click_on_item(1)
    end

    def click_on_second_item
      click_on_item(2)
    end

    def click_on_third_item
      click_on_item(3)
    end

    def click_on_fourth_item
      click_on_item(4)
    end

    def retry_block(max_attempts: 3)
      attempts = 1

      begin
        yield
      rescue Minitest::Assertion => e
        raise e if attempts >= max_attempts
        attempts += 1
        retry
      end
    end

    def open_panel_via_keyboard
      retry_block do
        focus_on_invoker_button

        # open menu, "click" on first item
        keyboard.type(:enter)
        assert_selector "anchored-position:popover-open" # wait for menu to open

        # make sure the first list item is the active element
        assert_selector "button[role=menuitem], button[role=menuitemradio], button[role=menuitemcheckbox]" do |button|
          page.evaluate_script("document.activeElement === arguments[0]", button)
        end
      end
    end

    def close_dialog
      find("[data-close-dialog-id][aria-label=Close]").click
    end

    def focus_on_invoker_button
      page.evaluate_script(<<~JS)
        document.querySelector('action-menu button[aria-controls]').focus()
      JS
    end

    def assert_no_alert(message = nil, &block)
      accept_alert(&block)
      assert false, message || "Unexpected alert dialog"
    rescue Capybara::ModalNotFound
      # expected behavior
    end

    ########## TESTS ############

    def test_dynamic_labels
      visit_preview(:single_select_with_internal_label)
      assert_selector("action-menu button[aria-controls]", text: "Menu: Quote reply")

      click_on_invoker_button
      click_on_first_item

      assert_selector("action-menu button[aria-controls]", text: "Menu: Copy link")

      click_on_invoker_button
      click_on_first_item

      assert_selector("action-menu button[aria-controls]", text: "Menu")
    end

    def test_anchor_align
      visit_preview(:align_end)

      click_on_invoker_button

      assert_selector("anchored-position[align=end]")
    end

    def test_action_js_onclick
      visit_preview(:with_actions)

      click_on_invoker_button

      accept_alert do
        click_on_first_item
      end
    end

    def test_action_js_keydown
      visit_preview(:with_actions)

      open_panel_via_keyboard

      accept_alert do
        # open menu, "click" on first item
        keyboard.type(:enter)
      end
    end

    def test_action_js_keydown_space
      visit_preview(:with_actions)

      open_panel_via_keyboard

      accept_alert do
        # open menu, "click" on first item
        keyboard.type(:space)
      end
    end

    def test_action_js_disabled
      visit_preview(:with_actions, disable_items: true)

      click_on_invoker_button

      assert_no_alert do
        click_on_first_item
      end
    end

    def test_action_js_disabled_keydown
      visit_preview(:with_actions, disable_items: true)

      open_panel_via_keyboard

      assert_no_alert do
        # open menu, "click" on first item
        keyboard.type(:enter)
      end
    end

    def test_action_js_disabled_keydown_space
      visit_preview(:with_actions, disable_items: true)

      open_panel_via_keyboard

      assert_no_alert do
        # open menu, "click" on first item
        keyboard.type(:space)
      end
    end

    def test_action_keydown_on_icon_button
      visit_preview(:with_icon_button)

      open_panel_via_keyboard

      assert_selector "anchored-position"
    end

    def test_action_anchor
      visit_preview(:with_actions)

      click_on_invoker_button
      click_on_second_item

      assert_selector ".action-menu-landing-page", text: "Hello world!"
    end

    def test_action_anchor_keydown
      visit_preview(:with_actions)

      open_panel_via_keyboard

      # arrow down to second item, "click" second item
      keyboard.type(:down, :enter)

      assert_selector ".action-menu-landing-page", text: "Hello world!"
    end

    def test_action_anchor_keydown_space
      visit_preview(:with_actions)

      open_panel_via_keyboard

      # arrow down to second item, "click" second item
      keyboard.type(:down, :space)

      assert_selector ".action-menu-landing-page", text: "Hello world!"
    end

    def test_action_anchor_disabled
      visit_preview(:with_actions, disable_items: true)

      click_on_invoker_button
      click_on_second_item

      # assert no navigation took place
      refute_selector ".action-menu-landing-page", text: "Hello world!"
    end

    def test_action_anchor_disabled_keydown
      visit_preview(:with_actions, disable_items: true)

      open_panel_via_keyboard

      # arrow down to second item, "click" second item
      keyboard.type(:down, :enter)

      # assert no navigation took place
      refute_selector ".action-menu-landing-page", text: "Hello world!"
    end

    def test_action_anchor_disabled_keydown_space
      visit_preview(:with_actions, disable_items: true)

      open_panel_via_keyboard

      # arrow down to second item, "click" second item
      keyboard.type(:down, :space)

      # assert no navigation took place
      refute_selector ".action-menu-landing-page", text: "Hello world!"
    end

    def test_action_clipboard_copy
      visit_preview(:with_actions)

      click_on_invoker_button

      clipboard_text = capture_clipboard do
        click_on_third_item
      end

      assert_equal clipboard_text, "Text to copy"
    end

    def test_action_clipboard_copy_keydown
      visit_preview(:with_actions)

      open_panel_via_keyboard

      clipboard_text = capture_clipboard do
        # arrow down to third item, "click" third item
        keyboard.type(:down, :down, :enter)
      end

      assert_equal clipboard_text, "Text to copy"
    end

    def test_action_clipboard_copy_keydown_space
      visit_preview(:with_actions)

      open_panel_via_keyboard

      clipboard_text = capture_clipboard do
        # open menu, arrow down to third item, "click" third item
        keyboard.type(:down, :down, :space)
      end

      assert_equal clipboard_text, "Text to copy"
    end

    def test_action_clipboard_copy_disabled
      visit_preview(:with_actions, disable_items: true)

      click_on_invoker_button

      clipboard_text = capture_clipboard do
        click_on_third_item
      end

      assert_nil clipboard_text
    end

    def test_action_clipboard_copy_disabled_keydown
      visit_preview(:with_actions, disable_items: true)

      open_panel_via_keyboard

      clipboard_text = capture_clipboard do
        # arrow down to third item, "click" third item
        keyboard.type(:down, :down, :enter)
      end

      assert_nil clipboard_text
    end

    def test_action_clipboard_copy_disabled_keydown_space
      visit_preview(:with_actions, disable_items: true)

      open_panel_via_keyboard

      clipboard_text = capture_clipboard do
        # arrow down to third item, "click" third item
        keyboard.type(:down, :down, :space)
      end

      assert_nil clipboard_text
    end

    def test_first_item_is_focused_on_invoker_keydown
      visit_preview(:with_actions)

      open_panel_via_keyboard

      assert_equal page.evaluate_script("document.activeElement").text, "Alert"
    end

    def test_first_item_is_focused_on_invoker_click
      visit_preview(:with_actions)

      click_on_invoker_button

      assert_equal page.evaluate_script("document.activeElement").text, "Alert"
    end

    def test_opens_dialog
      visit_preview(:opens_dialog)

      click_on_invoker_button
      click_on_second_item

      assert_selector "dialog[open]"

      # opening the dialog should close the menu
      refute_selector "action-menu ul li"
    end

    def test_open_then_closing_dialog_restores_focus
      visit_preview(:opens_dialog)

      click_on_invoker_button
      click_on_second_item

      assert_selector "dialog[open]"

      close_dialog

      assert_equal page.evaluate_script("document.activeElement").text, "Menu"
    end

    def test_opens_dialog_on_keydown
      visit_preview(:opens_dialog)

      open_panel_via_keyboard

      # arrow down to second item, "click" second item
      keyboard.type(:down, :enter)

      assert_selector "dialog#my-dialog"
    end

    def test_opens_dialog_on_keydown_space
      visit_preview(:opens_dialog)

      open_panel_via_keyboard

      # arrow down to second item, "click" second item
      keyboard.type(:down, :space)

      assert_selector "dialog#my-dialog"
    end

    def test_single_select_form_submission
      visit_preview(:single_select_form, route_format: :json)

      click_on_invoker_button
      click_on_first_item

      find("input[type=submit]").click

      # for some reason the JSON response is wrapped in HTML, I have no idea why
      response = JSON.parse(find("pre").text)
      assert_equal "fast_forward", response["value"]
    end

    def test_single_select_form_uses_label_if_no_value_provided
      visit_preview(:single_select_form, route_format: :json)

      click_on_invoker_button
      click_on_fourth_item

      find("input[type=submit]").click

      # for some reason the JSON response is wrapped in HTML, I have no idea why
      response = JSON.parse(find("pre").text)
      assert_equal "Resolve", response["value"]
    end

    def test_multiple_select_form_submission
      visit_preview(:multiple_select_form, route_format: :json)

      click_on_invoker_button
      click_on_first_item
      click_on_second_item

      # close the menu to reveal the submit button
      keyboard.type(:escape)

      find("input[type=submit]").click

      # for some reason the JSON response is wrapped in HTML, I have no idea why
      response = JSON.parse(find("pre").text)

      # "ours" is pre-selected
      assert_equal %w[fast_forward recursive ours], response["value"]
    end

    def test_multiple_select_form_uses_label_if_no_value_provided
      visit_preview(:multiple_select_form, route_format: :json)

      click_on_invoker_button
      click_on_first_item
      click_on_fourth_item

      # close the menu to reveal the submit button
      keyboard.type(:escape)

      find("input[type=submit]").click

      # for some reason the JSON response is wrapped in HTML, I have no idea why
      response = JSON.parse(find("pre").text)

      # "ours" is pre-selected
      assert_equal %w[fast_forward ours Resolve], response["value"]
    end

    def test_multiple_select_does_not_set_dynamic_label_for_preselected_item
      visit_preview(:multiple_select_form, route_format: :json)
      assert_selector("action-menu[data-ready='true'] button[aria-controls]", exact_text: "Strategy")
    end

    def test_individual_items_can_submit_post_requests_via_forms
      visit_preview(:with_actions, route_format: :json)

      click_on_invoker_button
      click_on_fourth_item

      response = JSON.parse(find("pre").text)
      assert_equal "bar", response["value"]
    end

    def test_single_select_items_can_submit_forms
      visit_preview(:single_select_form_items, route_format: :json)

      click_on_invoker_button
      click_on_first_item

      # for some reason the JSON response is wrapped in HTML, I have no idea why
      response = JSON.parse(find("pre").text)
      assert_equal "group-by-repository", response["value"]
    end

    def test_single_select_items_can_submit_forms_on_enter
      visit_preview(:single_select_form_items, route_format: :json)

      open_panel_via_keyboard

      # "click" first item
      keyboard.type(:enter)

      # for some reason the JSON response is wrapped in HTML, I have no idea why
      response = JSON.parse(find("pre").text)
      assert_equal "group-by-repository", response["value"]
    end

    def test_single_select_items_can_submit_forms_on_keydown_space
      visit_preview(:single_select_form_items, route_format: :json)

      open_panel_via_keyboard

      # "click" first item
      keyboard.type(:space)

      # for some reason the JSON response is wrapped in HTML, I have no idea why
      response = JSON.parse(find("pre").text)
      assert_equal "group-by-repository", response["value"]
    end

    def test_single_select_items_can_submit_forms_with_multiple_fields
      visit_preview(:single_select_form_items, route_format: :json)

      click_on_invoker_button
      click_on_first_item

      # for some reason the JSON response is wrapped in HTML, I have no idea why
      response = JSON.parse(find("pre").text)
      assert_equal "query", response.dig("other_params", "query")
    end

    def test_deferred_loading
      visit_preview(:with_deferred_content)

      click_on_invoker_button

      assert_selector "action-menu ul li", text: "Copy link"
      assert_selector "action-menu ul li", text: "Quote reply"
      assert_selector "action-menu ul li", text: "Reference in new issue"

      assert_equal page.evaluate_script("document.activeElement").text, "Copy link"
    end

    def test_deferred_loading_on_keydown
      visit_preview(:with_deferred_content)

      open_panel_via_keyboard

      # wait for menu to load
      assert_selector "action-menu ul li", text: "Copy link"
      assert_equal page.evaluate_script("document.activeElement").text, "Copy link"
    end

    def test_deferred_dialog_opens
      visit_preview(:with_deferred_content)

      click_on_invoker_button
      # wait for items to load
      assert_selector "action-menu ul li"
      click_on_fourth_item

      assert_selector "dialog[open]"

      # menu should close
      refute_selector "action-menu ul li"
    end

    def test_opening_second_menu_closes_first_menu
      visit_preview(:two_menus)

      find("#menu-1-button").click

      assert_selector "action-menu ul li", text: "Eat a dot"
      refute_selector "action-menu ul li", text: "Stomp a turtle"

      find("#menu-2-button").click

      refute_selector "action-menu ul li", text: "Eat a dot"
      assert_selector "action-menu ul li", text: "Stomp a turtle"
    end

    def test_single_select_item_checked
      visit_preview(:single_select)

      click_on_invoker_button
      click_on_second_item

      # clicking item closes menu, so checked item is hidden
      assert_selector "[aria-checked=true]", text: "Recursive", visible: :hidden
    end

    def test_single_select_item_checked_via_keyboard_enter
      visit_preview(:single_select)

      open_panel_via_keyboard
      keyboard.type(:enter)

      # activating item closes menu, so checked item is hidden
      assert_selector "[aria-checked=true]", text: "Fast forward", visible: :hidden

      open_panel_via_keyboard
      keyboard.type(:down, :enter)

      assert_selector "[aria-checked=true]", text: "Recursive", visible: :hidden
    end

    def test_single_select_item_checked_via_keyboard_space
      visit_preview(:single_select)

      open_panel_via_keyboard

      # "click" on first item
      keyboard.type(:space)

      # activating item closes menu, so checked item is hidden
      assert_selector "[aria-checked=true]", text: "Fast forward", visible: :hidden

      open_panel_via_keyboard

      keyboard.type(:down, :space)
      assert_selector "[aria-checked=true]", text: "Recursive", visible: :hidden
    end

    def test_single_select_item_unchecks_previously_checked_item
      visit_preview(:single_select)

      click_on_invoker_button
      click_on_third_item

      # clicking item closes menu, so checked item is hidden
      refute_selector "[aria-checked=true]", text: "Recursive", visible: :hidden

      click_on_invoker_button
      click_on_second_item

      # clicking item closes menu, so checked item is hidden
      assert_selector "[aria-checked=true]", text: "Recursive", visible: :hidden
    end

    def test_single_selected_item_cannot_be_unchecked
      visit_preview(:single_select)

      click_on_invoker_button
      click_on_second_item

      click_on_invoker_button
      click_on_second_item

      # clicking item closes menu, so checked item is hidden
      assert_selector "[aria-checked=true]", text: "Recursive", visible: :hidden
    end

    def test_multi_select_items_checked
      visit_preview(:multiple_select)

      click_on_invoker_button
      click_on_second_item
      click_on_third_item

      # clicking item closes menu, so checked item is hidden
      assert_selector "[aria-checked=true]", text: "jonrohan"
      assert_selector "[aria-checked=true]", text: "broccolinisoup"
    end

    def test_multi_select_items_checked_via_keyboard_enter
      visit_preview(:multiple_select)

      open_panel_via_keyboard

      # select first item
      keyboard.type(:enter)

      assert_selector "[aria-checked=true]", text: "langermank"

      # select second item
      keyboard.type(:down, :enter)

      assert_selector "[aria-checked=true]", text: "langermank"
      assert_selector "[aria-checked=true]", text: "jonrohan"
    end

    def test_multi_select_items_checked_via_keyboard_space
      visit_preview(:multiple_select)

      open_panel_via_keyboard

      # select first item
      keyboard.type(:space)

      assert_selector "[aria-checked=true]", text: "langermank"

      # select second item
      keyboard.type(:down, :space)

      assert_selector "[aria-checked=true]", text: "langermank"
      assert_selector "[aria-checked=true]", text: "jonrohan"
    end

    def test_multi_select_items_can_be_unchecked
      visit_preview(:multiple_select)

      click_on_invoker_button
      click_on_second_item
      click_on_third_item

      assert_selector "[aria-checked=true]", text: "jonrohan"
      assert_selector "[aria-checked=true]", text: "broccolinisoup"

      click_on_second_item
      click_on_third_item

      refute_selector "[aria-checked=true]"
    end

    def test_closes_menu_on_focus_out
      visit_preview(:default)

      # open menu
      click_on_invoker_button
      assert_selector "action-menu ul li"

      # focus on invoker element
      focus_on_invoker_button

      # list items should no longer be visible
      refute_selector "action-menu ul li"
    end

    def test_closes_menu_when_open_on_invoker_click
      visit_preview(:default)

      click_on_invoker_button
      assert_selector "action-menu ul li"

      # clicking the invoker a second time should close the menu
      click_on_invoker_button(expect_to_open: false)
      refute_selector "action-menu ul li"
    end

    def test_unhidden_disabled_item_cannot_be_checked
      visit_preview(:single_select)

      click_on_invoker_button
      refute_selector "li[data-item-id=hidden]"

      evaluate_multiline_script(<<~JS)
        const menu = document.querySelector('action-menu')
        menu.showItem(menu.getItemById('hidden'))
      JS

      assert_selector "li[data-item-id=hidden]"

      click_on_item_by_id("hidden")
      refute_selector "li [aria-checked=true]"
    end

    def test_hide_item_via_js_api
      visit_preview(:single_select)

      click_on_invoker_button
      assert_selector "li[data-item-id=recursive]"

      evaluate_multiline_script(<<~JS)
        const menu = document.querySelector('action-menu')
        menu.hideItem(menu.getItemById('recursive'));
      JS

      refute_selector "li[data-item-id=recursive]"
    end

    def test_show_item_via_js_api
      visit_preview(:single_select)

      click_on_invoker_button
      refute_selector "li[data-item-id=hidden]"

      evaluate_multiline_script(<<~JS)
        const menu = document.querySelector('action-menu')
        menu.showItem(menu.getItemById('hidden'))
      JS

      assert_selector "li[data-item-id=hidden]"
    end

    def test_disable_item_via_js_api
      visit_preview(:single_select)

      click_on_invoker_button
      refute_selector "li[data-item-id=resolve] [aria-disabled=true]"

      evaluate_multiline_script(<<~JS)
        const menu = document.querySelector('action-menu')
        menu.disableItem(menu.getItemById('resolve'))
      JS

      assert_selector "li[data-item-id=resolve] [aria-disabled=true]"
    end

    def test_enable_item_via_js_api
      visit_preview(:single_select)

      click_on_invoker_button
      assert_selector "li[data-item-id=disabled] [aria-disabled=true]"

      evaluate_multiline_script(<<~JS)
        const menu = document.querySelector('action-menu')
        menu.enableItem(menu.getItemById('disabled'))
      JS

      refute_selector "li[data-item-id=disabled] [aria-disabled=true]"
    end

    def test_check_item_via_js_api
      visit_preview(:single_select)

      click_on_invoker_button
      refute_selector "li[data-item-id=recursive] [aria-checked=true]"

      evaluate_multiline_script(<<~JS)
        const menu = document.querySelector('action-menu')
        menu.checkItem(menu.getItemById('recursive'))
      JS

      click_on_invoker_button
      assert_selector "li[data-item-id=recursive] [aria-checked=true]"
    end

    def test_uncheck_item_via_js_api
      # use multiple_select preview here because single-select menus do not allow unchecking checked items
      visit_preview(:multiple_select)

      click_on_invoker_button
      click_on_item_by_id("jon")

      assert_selector "li[data-item-id=jon] [aria-checked=true]"

      evaluate_multiline_script(<<~JS)
        const menu = document.querySelector('action-menu')
        menu.uncheckItem(menu.getItemById('jon'))
      JS

      refute_selector "li[data-item-id=jon] [aria-checked=true]"
    end

    def test_fires_event_on_activation
      visit_preview(:single_select)

      evaluate_multiline_script(<<~JS)
        window.activatedItemText = null
        window.activatedItemChecked = false

        document.querySelector('action-menu').addEventListener('itemActivated', (event) => {
          window.activatedItemText = event.detail.item.innerText
          window.activatedItemChecked = event.detail.checked
        })
      JS

      click_on_invoker_button
      click_on_first_item

      assert page.evaluate_script("window.activatedItemChecked")
      assert_equal "Fast forward", page.evaluate_script("window.activatedItemText")
    end

    def test_closed_anchored_position_skips_update_on_connect_and_positions_on_open
      visit_preview(:default)

      result = driver.evaluate_async_script(<<~JS)
        const callback = arguments[arguments.length - 1]
        const origUpdate = window.AnchoredPositionElement.prototype.update
        const updatedIds = []
        window.AnchoredPositionElement.prototype.update = function() {
          updatedIds.push(this.id)
          return origUpdate.call(this)
        }

        const btn = document.createElement('button')
        btn.id = 'test-anchor-btn'
        btn.textContent = 'Anchor'

        const closedPopover = document.createElement('anchored-position')
        closedPopover.id = 'closed-popover-anchor'
        closedPopover.setAttribute('anchor', 'test-anchor-btn')
        closedPopover.setAttribute('popover', 'auto')
        closedPopover.textContent = 'Closed'

        const visibleAnchor = document.createElement('anchored-position')
        visibleAnchor.id = 'visible-inline-anchor'
        visibleAnchor.setAttribute('anchor', 'test-anchor-btn')
        visibleAnchor.textContent = 'Visible'

        document.body.append(btn, closedPopover, visibleAnchor)
        const updatesAfterConnect = [...updatedIds]

        closedPopover.showPopover()
        requestAnimationFrame(() => requestAnimationFrame(() => {
          const closedTopAfterOpen = closedPopover.style.top
          const updatesAfterOpen = [...updatedIds]
          const countBeforeClose = updatedIds.length
          closedPopover.hidePopover()
          requestAnimationFrame(() => requestAnimationFrame(() => {
            const updatesAfterClose = updatedIds.slice(countBeforeClose)
            closedPopover.remove()
            visibleAnchor.remove()
            btn.remove()
            window.AnchoredPositionElement.prototype.update = origUpdate
            callback({updatesAfterConnect, updatesAfterOpen, updatesAfterClose, closedTopAfterOpen})
          }))
        }))
      JS

      refute_includes result["updatesAfterConnect"], "closed-popover-anchor"
      assert_includes result["updatesAfterConnect"], "visible-inline-anchor"
      assert_includes result["updatesAfterOpen"], "closed-popover-anchor"
      refute_includes result["updatesAfterClose"], "closed-popover-anchor"
      assert_match(/\d+px/, result["closedTopAfterOpen"])
    end

    def test_closed_anchored_position_ignores_late_intersection
      visit_preview(:default)

      result = evaluate_script(<<~JS)
        (() => {
          const iframe = document.createElement('iframe')
          document.body.append(iframe)
          const origUpdate = window.AnchoredPositionElement.prototype.update
          let notify
          iframe.contentWindow.IntersectionObserver = class {
            constructor(callback) { notify = callback }
            observe() {}
            unobserve() {}
          }

          try {
            const popover = document.createElement('anchored-position')
            popover.setAttribute('popover', 'auto')
            iframe.contentDocument.body.append(popover)

            let updates = 0
            window.AnchoredPositionElement.prototype.update = () => updates++
            const notifyIntersection = () => {
              updates = 0
              notify([{target: popover, isIntersecting: true}])
              return updates
            }

            popover.showPopover()
            const whileOpen = notifyIntersection()
            popover.hidePopover()
            return {whileOpen, afterClose: notifyIntersection()}
          } finally {
            window.AnchoredPositionElement.prototype.update = origUpdate
            iframe.remove()
          }
        })()
      JS

      assert_equal 1, result["whileOpen"]
      assert_equal 0, result["afterClose"]
    end

    def test_anchored_position_cleans_up_global_listeners_on_disconnect
      visit_preview(:default)

      result = evaluate_script(<<~JS)
        (() => {
          for (const el of [...document.querySelectorAll('anchored-position')]) el.remove()

          const activeWindowListeners = []
          const origWinAdd = window.addEventListener.bind(window)
          window.addEventListener = function(type, listener, options) {
            if (type === 'scroll' || type === 'resize') {
              activeWindowListeners.push({type, capture: Boolean(typeof options === 'object' ? options?.capture : options), signal: options?.signal})
            }
            return origWinAdd(type, listener, options)
          }

          try {
            const btn = document.createElement('button')
            btn.id = 'vp-anchor-btn'
            const vp = document.createElement('anchored-position')
            vp.setAttribute('anchor', 'vp-anchor-btn')
            vp.setAttribute('popover', 'auto')
            vp.setAttribute('display-in-viewport', '')
            document.body.append(btn, vp)

            const addedWhileConnected = activeWindowListeners.length
            const allActiveBeforeDisconnect = activeWindowListeners.every(l => !l.signal?.aborted)

            vp.remove()
            btn.remove()

            const allAbortedAfterDisconnect = activeWindowListeners.every(l => l.signal?.aborted)
            return {addedWhileConnected, allActiveBeforeDisconnect, allAbortedAfterDisconnect}
          } finally {
            window.addEventListener = origWinAdd
          }
        })()
      JS

      assert_operator result["addedWhileConnected"], :>=, 3
      assert result["allActiveBeforeDisconnect"]
      assert result["allAbortedAfterDisconnect"]
    end

    def test_anchored_position_partitions_observers_per_document
      visit_preview(:default)

      result = driver.evaluate_async_script(<<~JS)
        const callback = arguments[arguments.length - 1]
        for (const el of [...document.querySelectorAll('anchored-position')]) el.remove()

        const iframe = document.createElement('iframe')
        document.body.append(iframe)
        const iframeWin = iframe.contentWindow
        const iframeDoc = iframe.contentDocument

        const parentSignals = []
        const iframeSignals = []
        const origParentAdd = window.addEventListener.bind(window)
        const origIframeAdd = iframeWin.addEventListener.bind(iframeWin)

        window.addEventListener = function(type, listener, options) {
          if (type === 'scroll' || type === 'resize') parentSignals.push(options?.signal)
          return origParentAdd(type, listener, options)
        }
        iframeWin.addEventListener = function(type, listener, options) {
          if (type === 'scroll' || type === 'resize') iframeSignals.push(options?.signal)
          return origIframeAdd(type, listener, options)
        }

        const parentBtn = document.createElement('button')
        parentBtn.id = 'parent-vp-btn'
        const parentVp = document.createElement('anchored-position')
        parentVp.setAttribute('anchor', 'parent-vp-btn')
        parentVp.setAttribute('popover', 'auto')
        parentVp.setAttribute('display-in-viewport', '')
        document.body.append(parentBtn, parentVp)

        const iframeBtn = iframeDoc.createElement('button')
        iframeBtn.id = 'iframe-vp-btn'
        const iframeVp = document.createElement('anchored-position')
        iframeVp.setAttribute('anchor', 'iframe-vp-btn')
        iframeVp.setAttribute('popover', 'auto')
        iframeVp.setAttribute('display-in-viewport', '')
        iframeDoc.body.append(iframeBtn, iframeVp)
        iframeVp.showPopover()

        let iframeUpdates = 0
        const origUpdate = iframeVp.update
        iframeVp.update = function() {
          iframeUpdates++
          return origUpdate.call(this)
        }

        requestAnimationFrame(() => {
          iframeUpdates = 0
          iframeWin.visualViewport?.dispatchEvent(new iframeWin.Event('resize'))
          const updatesAfterIframeViewportResize = iframeUpdates

          parentVp.remove()
          parentBtn.remove()
          const parentAbortedAfterParentRemove = parentSignals.length > 0 && parentSignals.every(s => s?.aborted)
          const iframeStillActiveAfterParentRemove = iframeSignals.length > 0 && iframeSignals.every(s => !s?.aborted)

          iframeUpdates = 0
          iframeWin.visualViewport?.dispatchEvent(new iframeWin.Event('resize'))
          const updatesAfterParentRemoved = iframeUpdates

          iframeVp.hidePopover()
          iframeVp.remove()
          iframeBtn.remove()
          const iframeAbortedAfterIframeRemove = iframeSignals.every(s => s?.aborted)

          window.addEventListener = origParentAdd
          iframeWin.addEventListener = origIframeAdd
          iframe.remove()

          callback({
            parentListenerCount: parentSignals.length,
            iframeListenerCount: iframeSignals.length,
            updatesAfterIframeViewportResize,
            parentAbortedAfterParentRemove,
            iframeStillActiveAfterParentRemove,
            updatesAfterParentRemoved,
            iframeAbortedAfterIframeRemove,
          })
        })
      JS

      assert_operator result["parentListenerCount"], :>=, 3
      assert_operator result["iframeListenerCount"], :>=, 3
      assert_operator result["updatesAfterIframeViewportResize"], :>=, 1
      assert result["parentAbortedAfterParentRemove"]
      assert result["iframeStillActiveAfterParentRemove"]
      assert_operator result["updatesAfterParentRemoved"], :>=, 1
      assert result["iframeAbortedAfterIframeRemove"]
    end
  end
end

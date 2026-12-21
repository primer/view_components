# frozen_string_literal: true

require "system/test_case"

module Alpha
  class IntegrationTooltipTest < System::TestCase
    def test_renders
      visit_preview(:default)

      assert_selector("button[id='button-with-tooltip']")
      assert_selector("tool-tip[for='button-with-tooltip'][data-view-component][role='tooltip']", text: "You can press a button", visible: :hidden)
      assert_equal(find("button")["aria-describedby"], find("tool-tip", visible: :hidden)["id"])
    end

    def test_appears_and_positions_on_focus_of_button
      visit_preview(:default)

      assert_selector("tool-tip.position-absolute.sr-only", visible: :hidden)
      assert(!find("tool-tip", visible: :hidden)["style"].present?) # position not set on initial load

      find("button").send_keys("tab") # sends focus to button

      assert_selector("tool-tip.position-absolute", visible: true)
      refute_selector("tool-tip.position-absolute.sr-only", visible: true)
      style = find("tool-tip", visible: true)["style"]
      assert_equal(true, style.include?("top"))
      assert_equal(true, style.include?("left"))
    end

    def test_appears_and_positions_on_hover_of_button
      visit_preview(:default)

      assert(!find("tool-tip", visible: :hidden)["style"].present?) # position not set on initial load
      assert_selector("tool-tip.position-absolute.sr-only", visible: :hidden)

      find("button").hover

      assert_selector("tool-tip.position-absolute", visible: true)
      refute_selector("tool-tip.position-absolute.sr-only", visible: true)
      style = find("tool-tip", visible: true)["style"]
      assert_equal(true, style.include?("top"))
      assert_equal(true, style.include?("left"))
    end

    def test_hides_tooltip_on_escape
      visit_preview(:default)

      find("button").send_keys("tab") # focus
      assert_selector("tool-tip", visible: true)

      find("button").send_keys(:escape)
      assert_selector("tool-tip", visible: :hidden)
    end

    def test_appends_to_existing_aria_describedby
      visit_preview(:description_tooltip_on_button_with_existing_describedby)

      tooltip_id = find("tool-tip", visible: :hidden)["id"]
      assert_equal("existing-description-id #{tooltip_id}", find("button")["aria-describedby"])
    end

    def test_does_not_render_duplicate_describedby_id_when_attribute_callback_triggered
      visit_preview(:description_tooltip_on_button_with_existing_describedby)

      tooltip_id = find("tool-tip", visible: :hidden)["id"]
      assert_equal("existing-description-id #{tooltip_id}", find("button")["aria-describedby"])
      evaluate_script("(function(el) {
        return (
          el.setAttribute('data-type', 'label')
        );
      })(arguments[0]);", find("tool-tip", visible: :hidden))
      evaluate_script("(function(el) {
        return (
          el.setAttribute('data-type', 'description')
        );
      })(arguments[0]);", find("tool-tip", visible: :hidden))
      assert_equal("existing-description-id #{tooltip_id}", find("button")["aria-describedby"])
    end

    def test_never_aria_hidden_when_tooltip_is_description
      visit_preview(:default)

      assert_selector("tool-tip.sr-only", visible: :hidden)
      refute_selector("tool-tip.sr-only[aria-hidden]", visible: :hidden)

      find("button").send_keys("tab") # focus

      refute_selector("tool-tip.sr-only", visible: :hidden)
      assert_selector("tool-tip", visible: :visible)
      refute_selector("tool-tip[aria-hidden]", visible: :visible)
    end

    def test_does_not_overflow_and_affect_layout
      visit_preview(:with_right_most_position)
      tooltip_in_viewport = evaluate_script("(function(el) {
        return (
          el.getBoundingClientRect().right <= (window.innerWidth || document.documentElement.clientWidth) + 1
        );
      })(arguments[0]);", find("tool-tip", visible: :hidden))

      assert_equal(true, tooltip_in_viewport)
    end

    def test_only_one_visible_at_a_time
      visit_preview(:with_multiple_on_a_page)

      assert_selector("tool-tip.sr-only[for='button-1']", visible: :hidden)
      assert_selector("tool-tip.sr-only[for='button-2']", visible: :hidden)
      assert_selector("tool-tip.sr-only[for='button-3']", visible: :hidden)

      find("button#button-1").send_keys("tab") # focus

      assert_selector("tool-tip[for='button-1']", visible: :visible)
      assert_selector("tool-tip.sr-only[for='button-2']", visible: :hidden)
      assert_selector("tool-tip.sr-only[for='button-3']", visible: :hidden)

      find("button#button-2").hover

      assert_selector("tool-tip.sr-only[for='button-1']", visible: :hidden)
      assert_selector("tool-tip[for='button-2']", visible: :visible)
      assert_selector("tool-tip.sr-only[for='button-3']", visible: :hidden)
    end

    def test_tooltip_hidden_after_focus_change
      visit_preview(:tooltip_with_dialog_moving_focus_to_input)

      assert_selector("tool-tip[for='dialog-show-my-dialog']", visible: :hidden)

      find("button#dialog-show-my-dialog").hover

      assert_selector("tool-tip[for='dialog-show-my-dialog']", visible: :visible)

      find("button#dialog-show-my-dialog").click

      find("dialog#my-dialog button#yes-button").click

      assert_selector("tool-tip[for='dialog-show-my-dialog']", visible: :hidden)
    end

    def test_tooltip_escape_hides_only_tooltip
      visit_preview(:tooltip_inside_primer_overlay)

      find("button[popovertarget]").click

      assert_selector("anchored-position[popover]", visible: :visible)

      assert_selector("tool-tip[for='overlay-button']", visible: :hidden)

      find("button#overlay-button").hover

      assert_selector("tool-tip[for='overlay-button']", visible: :visible)

      find("button#overlay-button").send_keys(:escape)

      assert_selector("tool-tip[for='overlay-button']", visible: :hidden)

      assert_selector("anchored-position[popover]", visible: :visible)
    end

    def test_shares_adopted_stylesheet_across_instances
      visit_preview(:with_multiple_on_a_page)

      result = evaluate_script(<<~JS)
        (() => {
          const tips = [...document.querySelectorAll('tool-tip')]
          const sheets = tips.map(t => t.shadowRoot?.adoptedStyleSheets)
          const styleTags = tips.map(t => t.shadowRoot?.querySelectorAll('style').length ?? 0)
          const allShareSheet = sheets.every(s => s && s.length === 1 && s[0] === sheets[0][0])

          // Verify fallback to <style> when styles() is overridden on an instance
          const btn = document.createElement('button')
          btn.id = 'custom-style-btn'
          const customTip = document.createElement('tool-tip')
          customTip.setAttribute('for', 'custom-style-btn')
          customTip.setAttribute('popover', 'manual')
          customTip.textContent = 'Custom'
          customTip.styles = () => ':host { color: red; }'
          document.body.append(btn, customTip)
          const fallbackStyleCount = customTip.shadowRoot?.querySelectorAll('style').length ?? 0
          const fallbackAdoptedCount = customTip.shadowRoot?.adoptedStyleSheets?.length ?? 0
          customTip.remove()
          btn.remove()

          return {count: tips.length, allShareSheet, styleTags, fallbackStyleCount, fallbackAdoptedCount}
        })()
      JS

      assert_equal 3, result["count"]
      assert result["allShareSheet"], "Expected all tooltips to share one adopted CSSStyleSheet"
      assert_equal [0, 0, 0], result["styleTags"]
      assert_equal 1, result["fallbackStyleCount"]
      assert_equal 0, result["fallbackAdoptedCount"]

      # Verify moving a connected tooltip into another document re-adopts the destination document's stylesheet
      iframe_result = evaluate_script(<<~JS)
        (() => {
          const iframe = document.createElement('iframe')
          document.body.append(iframe)
          try {
            const tip = document.querySelector('tool-tip')
            const originalSheet = tip.shadowRoot.adoptedStyleSheets[0]
            iframe.contentDocument.body.append(tip)
            const adoptedCount = tip.shadowRoot.adoptedStyleSheets.length
            const newSheet = tip.shadowRoot.adoptedStyleSheets[0]
            const fallbackStyleCount = tip.shadowRoot.querySelectorAll('style').length
            document.body.append(tip)
            const restoredSheet = tip.shadowRoot.adoptedStyleSheets[0]
            return {
              adoptedCount,
              hasDifferentSheetInIframe: Boolean(newSheet && newSheet !== originalSheet),
              fallbackStyleCount,
              restoredOriginalSheet: restoredSheet === originalSheet,
            }
          } finally {
            iframe.remove()
          }
        })()
      JS

      assert_equal 1, iframe_result["adoptedCount"]
      assert iframe_result["hasDifferentSheetInIframe"]
      assert_equal 0, iframe_result["fallbackStyleCount"]
      assert iframe_result["restoredOriginalSheet"]

      # Verify fallback <style> is still installed when a polyfill injects a <style> during attachShadow()
      # and constructed stylesheets are unavailable in that document
      polyfill_fallback = evaluate_script(<<~JS)
        (() => {
          const iframe = document.createElement('iframe')
          document.body.append(iframe)
          try {
            const iframeWin = iframe.contentWindow
            const iframeDoc = iframe.contentDocument
            const origAttachShadow = Element.prototype.attachShadow
            iframeWin.CSSStyleSheet = function() { throw new Error('unsupported') }
            const btn = iframeDoc.createElement('button')
            btn.id = 'polyfill-style-btn'
            const tip = document.createElement('tool-tip')
            tip.setAttribute('for', 'polyfill-style-btn')
            tip.setAttribute('popover', 'manual')
            tip.textContent = 'Polyfill fallback'
            tip.attachShadow = function(init) {
              const shadow = origAttachShadow.call(this, init)
              const polyfillStyle = iframeDoc.createElement('style')
              polyfillStyle.textContent = ':host { display: none; }'
              shadow.appendChild(polyfillStyle)
              return shadow
            }
            iframeDoc.body.append(btn, tip)
            const styles = [...tip.shadowRoot.querySelectorAll('style')].map(s => s.textContent)
            return {
              styleCount: styles.length,
              hasTooltipStyles: styles.some(css => css.includes('--tool-tip-position-top')),
            }
          } finally {
            iframe.remove()
          }
        })()
      JS

      assert_equal 2, polyfill_fallback["styleCount"]
      assert polyfill_fallback["hasTooltipStyles"]
    end

    def test_shared_keydown_and_escape_handling_with_multiple_tooltips
      visit_preview(:with_multiple_on_a_page)

      # Non-Escape keystrokes should never invoke ToolTipElement#handleEvent
      keydown_handle_event_calls = evaluate_script(<<~JS)
        (() => {
          let calls = 0
          const orig = window.ToolTipElement.prototype.handleEvent
          window.ToolTipElement.prototype.handleEvent = function(event) {
            if (event.type === 'keydown') calls++
            return orig.call(this, event)
          }
          try {
            document.dispatchEvent(new KeyboardEvent('keydown', {key: 'a', bubbles: true, cancelable: true}))
            document.dispatchEvent(new KeyboardEvent('keydown', {key: 'Escape', bubbles: true, cancelable: true}))
            return calls
          } finally {
            window.ToolTipElement.prototype.handleEvent = orig
          }
        })()
      JS
      assert_equal 0, keydown_handle_event_calls

      # Escape when no tooltip is open must not be prevented
      closed_escape_prevented = evaluate_script(<<~JS)
        (() => {
          const event = new KeyboardEvent('keydown', {key: 'Escape', bubbles: true, cancelable: true})
          document.dispatchEvent(event)
          return event.defaultPrevented
        })()
      JS
      refute closed_escape_prevented

      # Open tooltip 1, dismiss via Escape (should preventDefault)
      find("button#button-1").hover
      assert_selector("tool-tip[for='button-1']", visible: :visible)
      open_escape_prevented = evaluate_script(<<~JS)
        (() => {
          const event = new KeyboardEvent('keydown', {key: 'Escape', bubbles: true, cancelable: true})
          document.dispatchEvent(event)
          return event.defaultPrevented
        })()
      JS
      assert open_escape_prevented
      assert_selector("tool-tip[for='button-1']", visible: :hidden)

      # Open tooltip 2, dismiss via Escape
      find("button#button-2").send_keys("tab")
      assert_selector("tool-tip[for='button-2']", visible: :visible)
      find("button#button-2").send_keys(:escape)
      assert_selector("tool-tip[for='button-2']", visible: :hidden)

      # Programmatic open (hiddenFromView = false and showPopover()) followed immediately by Escape
      programmatic_escape = driver.evaluate_async_script(<<~JS)
        const callback = arguments[arguments.length - 1]
        const tip = document.querySelector("tool-tip[for='button-1']")
        tip.hiddenFromView = false
        const e1 = new KeyboardEvent('keydown', {key: 'Escape', bubbles: true, cancelable: true})
        document.dispatchEvent(e1)
        queueMicrotask(() => {
          const closedAfterHiddenFromView = !tip.matches(':popover-open')
          tip.showPopover()
          const e2 = new KeyboardEvent('keydown', {key: 'Escape', bubbles: true, cancelable: true})
          document.dispatchEvent(e2)
          queueMicrotask(() => {
            const closedAfterShowPopover = !tip.matches(':popover-open')
            callback({
              e1Prevented: e1.defaultPrevented,
              closedAfterHiddenFromView,
              e2Prevented: e2.defaultPrevented,
              closedAfterShowPopover,
            })
          })
        })
      JS
      assert programmatic_escape["e1Prevented"]
      assert programmatic_escape["closedAfterHiddenFromView"]
      assert programmatic_escape["e2Prevented"]
      assert programmatic_escape["closedAfterShowPopover"]

      # Consecutive programmatic opens before async toggle runs must keep the newer tooltip open
      consecutive_open = driver.evaluate_async_script(<<~JS)
        const callback = arguments[arguments.length - 1]
        const tip1 = document.querySelector("tool-tip[for='button-1']")
        const tip2 = document.querySelector("tool-tip[for='button-2']")
        tip1.showPopover()
        tip2.showPopover()
        setTimeout(() => {
          const result = {
            tip1Open: tip1.matches(':popover-open'),
            tip2Open: tip2.matches(':popover-open'),
          }
          if (tip1.matches(':popover-open')) tip1.hidePopover()
          if (tip2.matches(':popover-open')) tip2.hidePopover()
          callback(result)
        }, 50)
      JS
      refute consecutive_open["tip1Open"]
      assert consecutive_open["tip2Open"]

      # Capture-phase toggle listener that closes tip1 and opens tip2 must not let tip1 dismiss tip2
      toggle_handoff = driver.evaluate_async_script(<<~JS)
        const callback = arguments[arguments.length - 1]
        const tip1 = document.querySelector("tool-tip[for='button-1']")
        const tip2 = document.querySelector("tool-tip[for='button-2']")
        const onToggle = event => {
          if (event.newState === 'open') {
            tip1.hidePopover()
            tip2.showPopover()
          }
        }
        tip1.addEventListener('toggle', onToggle, {capture: true, once: true})
        tip1.showPopover()
        setTimeout(() => {
          const result = {
            tip1Open: tip1.matches(':popover-open'),
            tip1SrOnly: tip1.classList.contains('sr-only'),
            tip2Open: tip2.matches(':popover-open'),
          }
          if (tip1.matches(':popover-open')) tip1.hidePopover()
          if (tip2.matches(':popover-open')) tip2.hidePopover()
          callback(result)
        }, 50)
      JS
      refute toggle_handoff["tip1Open"]
      assert toggle_handoff["tip1SrOnly"]
      assert toggle_handoff["tip2Open"]

      # Disconnecting all tooltips removes shared document listeners; reconnecting adds them once
      listener_counts = evaluate_script(<<~JS)
        (() => {
          const existing = [...document.querySelectorAll('tool-tip')]
          for (const el of existing) el.remove()

          const added = {keydown: 0, focusin: 0, focusout: 0}
          const removed = {keydown: 0, focusin: 0, focusout: 0}
          const origAdd = Document.prototype.addEventListener
          const origRemove = Document.prototype.removeEventListener
          Document.prototype.addEventListener = function(type, listener, options) {
            if (type in added) added[type]++
            return origAdd.call(this, type, listener, options)
          }
          Document.prototype.removeEventListener = function(type, listener, options) {
            if (type in removed) removed[type]++
            return origRemove.call(this, type, listener, options)
          }
          try {
            const t1 = document.createElement('tool-tip')
            t1.setAttribute('for', 'button-1')
            t1.setAttribute('popover', 'manual')
            const t2 = document.createElement('tool-tip')
            t2.setAttribute('for', 'button-2')
            t2.setAttribute('popover', 'manual')
            document.body.append(t1, t2)
            t1.remove()
            const removedAfterFirst = {...removed}
            t2.remove()
            return {added, removedAfterFirst, removedAfterAll: {...removed}}
          } finally {
            Document.prototype.addEventListener = origAdd
            Document.prototype.removeEventListener = origRemove
          }
        })()
      JS

      assert_equal({ "keydown" => 1, "focusin" => 1, "focusout" => 1 }, listener_counts["added"])
      assert_equal({ "keydown" => 0, "focusin" => 0, "focusout" => 0 }, listener_counts["removedAfterFirst"])
      assert_equal({ "keydown" => 1, "focusin" => 1, "focusout" => 1 }, listener_counts["removedAfterAll"])
    end

    def test_focusin_does_not_schedule_timer_when_no_tooltip_is_open
      visit_preview(:with_multiple_on_a_page)

      timer_calls = evaluate_script(<<~JS)
        (() => {
          let calls = 0
          const origSetTimeout = window.setTimeout
          window.setTimeout = function(...args) {
            calls++
            return origSetTimeout.apply(this, args)
          }
          try {
            const input = document.createElement('input')
            document.body.append(input)
            input.focus()
            input.remove()
            return calls
          } finally {
            window.setTimeout = origSetTimeout
          }
        })()
      JS

      assert_equal 0, timer_calls
    end
  end
end

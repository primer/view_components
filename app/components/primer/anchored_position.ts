import type {AnchorAlignment, AnchorSide, PositionSettings} from '@primer/behaviors'
import {getAnchoredPosition} from '@primer/behaviors'

const pixelTolerance = 1
const alternateSides: Partial<Record<AnchorSide, AnchorSide[]>> = {
  'outside-top': ['outside-bottom', 'outside-right', 'outside-left', 'outside-bottom'],
  'outside-bottom': ['outside-top', 'outside-right', 'outside-left', 'outside-bottom'],
  'outside-left': ['outside-right', 'outside-bottom', 'outside-top', 'outside-bottom'],
  'outside-right': ['outside-left', 'outside-bottom', 'outside-top', 'outside-bottom'],
}
const alternateAlignments: Record<AnchorAlignment, AnchorAlignment[]> = {
  start: ['end', 'center'],
  end: ['start', 'center'],
  center: ['end', 'start'],
}

function isVisible(element: HTMLElement) {
  return typeof element.checkVisibility === 'function' ? element.checkVisibility() : element.getClientRects().length > 0
}

const isPopoverOpen = (() => {
  let selector: string
  function setSelector(el: Element) {
    try {
      selector = ':popover-open'
      return el.matches(selector)
    } catch {
      try {
        selector = ':open'
        return el.matches(':open')
      } catch {
        selector = '.\\:popover-open'
        return el.matches('.\\:popover-open')
      }
    }
  }
  return (el: Element) => (selector ? el.matches(selector) : setSelector(el))
})()

interface DocumentObserverState {
  anchors: Set<AnchoredPositionElement>
  connectedAnchors: Set<AnchoredPositionElement>
  viewportAnchors: Set<AnchoredPositionElement>
  intersectionObserver: IntersectionObserver | null
  resizeObserver: ResizeObserver | null
  globalAbortController: AbortController | null
  viewportAbortController: AbortController | null
  observedDocumentElement: Element | null
  updateAnchors: () => void
  updateViewportAnchors: () => void
  updateScrollingViewportAnchors: (event: Event) => void
}

const {
  observe: updateWhenVisible,
  syncViewportAnchor,
  deactivateAnchor,
  reactivateAnchor,
} = (() => {
  const documentStates = new WeakMap<Document, DocumentObserverState>()
  const elementDocuments = new WeakMap<AnchoredPositionElement, Document>()

  function getDocumentState(doc: Document): DocumentObserverState {
    const existing = documentStates.get(doc)
    if (existing) return existing

    const anchors = new Set<AnchoredPositionElement>()
    const connectedAnchors = new Set<AnchoredPositionElement>()
    const viewportAnchors = new Set<AnchoredPositionElement>()

    const state: DocumentObserverState = {
      anchors,
      connectedAnchors,
      viewportAnchors,
      intersectionObserver: null,
      resizeObserver: null,
      globalAbortController: null,
      viewportAbortController: null,
      observedDocumentElement: null,
      updateAnchors() {
        for (const anchor of anchors) {
          if (!anchor.displayInViewport && (!anchor.hasAttribute('popover') || isPopoverOpen(anchor))) {
            anchor.update()
          }
        }
        for (const anchor of viewportAnchors) {
          if (isVisible(anchor)) anchor.update()
        }
      },
      updateViewportAnchors() {
        for (const anchor of viewportAnchors) {
          if (isVisible(anchor)) anchor.update()
        }
      },
      updateScrollingViewportAnchors(event: Event) {
        if (viewportAnchors.size === 0) return
        const target = event.target
        const NodeCtor = doc.defaultView?.Node ?? Node
        if (!(target instanceof NodeCtor) && !(target instanceof Node)) return
        for (const anchor of viewportAnchors) {
          if (isVisible(anchor) && !anchor.contains(target) && target.contains(anchor.anchorElement)) {
            anchor.update()
          }
        }
      },
    }

    documentStates.set(doc, state)
    return state
  }

  function ensureResizeObserver(doc: Document, state: DocumentObserverState) {
    if (!state.resizeObserver) {
      const ResizeObserverCtor = doc.defaultView?.ResizeObserver ?? ResizeObserver
      state.resizeObserver = new ResizeObserverCtor(state.updateAnchors)
    }
    return state.resizeObserver
  }

  function syncGlobalObservers(doc: Document, state: DocumentObserverState) {
    const needsGlobal = state.anchors.size > 0 || state.viewportAnchors.size > 0
    if (needsGlobal && !state.globalAbortController) {
      const win = doc.defaultView ?? window
      state.globalAbortController = new AbortController()
      const {signal} = state.globalAbortController
      // eslint-disable-next-line github/prefer-observers
      win.addEventListener('resize', state.updateAnchors, {signal})
      // eslint-disable-next-line github/prefer-observers
      win.addEventListener('scroll', state.updateAnchors, {signal})
      const resizeObserver = ensureResizeObserver(doc, state)
      state.observedDocumentElement = doc.documentElement
      if (state.observedDocumentElement) {
        resizeObserver.observe(state.observedDocumentElement)
      }
    } else if (!needsGlobal && state.globalAbortController) {
      state.globalAbortController.abort()
      state.globalAbortController = null
      if (state.observedDocumentElement) {
        state.resizeObserver?.unobserve(state.observedDocumentElement)
        state.observedDocumentElement = null
      }
    }
  }

  function syncViewportListeners(doc: Document, state: DocumentObserverState) {
    const needsViewport = state.viewportAnchors.size > 0
    if (needsViewport && !state.viewportAbortController) {
      const win = doc.defaultView ?? window
      state.viewportAbortController = new AbortController()
      const {signal} = state.viewportAbortController
      // eslint-disable-next-line github/prefer-observers
      win.addEventListener('scroll', state.updateScrollingViewportAnchors, {capture: true, signal})
      const visualViewport = win.visualViewport
      // eslint-disable-next-line github/prefer-observers
      visualViewport?.addEventListener('resize', state.updateViewportAnchors, {signal})
      // eslint-disable-next-line github/prefer-observers
      visualViewport?.addEventListener('scroll', state.updateViewportAnchors, {signal})
    } else if (!needsViewport && state.viewportAbortController) {
      state.viewportAbortController.abort()
      state.viewportAbortController = null
    }
  }

  function syncResizeObservation(doc: Document, state: DocumentObserverState, el: AnchoredPositionElement) {
    if (state.anchors.has(el) || state.viewportAnchors.has(el)) {
      ensureResizeObserver(doc, state).observe(el)
    } else {
      state.resizeObserver?.unobserve(el)
    }
  }

  function syncViewport(el: AnchoredPositionElement) {
    const doc = elementDocuments.get(el)
    if (!doc) return
    const state = documentStates.get(doc)
    if (!state || !state.connectedAnchors.has(el)) return
    if (el.displayInViewport) {
      state.viewportAnchors.add(el)
    } else {
      state.viewportAnchors.delete(el)
    }
    syncResizeObservation(doc, state, el)
    syncViewportListeners(doc, state)
    syncGlobalObservers(doc, state)
  }

  function observe(el: AnchoredPositionElement) {
    const doc = el.ownerDocument
    const state = getDocumentState(doc)
    elementDocuments.set(el, doc)
    state.connectedAnchors.add(el)
    if (el.displayInViewport) {
      state.viewportAnchors.add(el)
      syncResizeObservation(doc, state, el)
      syncViewportListeners(doc, state)
      syncGlobalObservers(doc, state)
    }
    if (!state.intersectionObserver) {
      const IntersectionObserverCtor = doc.defaultView?.IntersectionObserver ?? IntersectionObserver
      state.intersectionObserver = new IntersectionObserverCtor(entries => {
        for (const entry of entries) {
          const target = entry.target as AnchoredPositionElement
          // An entry can be delivered after its popover has closed.
          const isClosedPopover = target.hasAttribute('popover') && !isPopoverOpen(target)
          if (entry.isIntersecting && !isClosedPopover && state.connectedAnchors.has(target)) {
            state.anchors.add(target)
            syncResizeObservation(doc, state, target)
            syncGlobalObservers(doc, state)
            target.update()
          } else {
            state.anchors.delete(target)
            syncResizeObservation(doc, state, target)
            syncGlobalObservers(doc, state)
          }
        }
      })
    }
    state.intersectionObserver.observe(el)
    return () => {
      if (elementDocuments.get(el) === doc) {
        elementDocuments.delete(el)
      }
      state.connectedAnchors.delete(el)
      state.anchors.delete(el)
      state.viewportAnchors.delete(el)
      state.resizeObserver?.unobserve(el)
      state.intersectionObserver?.unobserve(el)
      syncViewportListeners(doc, state)
      syncGlobalObservers(doc, state)
    }
  }

  function deactivate(el: AnchoredPositionElement) {
    const doc = elementDocuments.get(el)
    if (!doc) return
    const state = documentStates.get(doc)
    if (!state || !state.anchors.delete(el)) return
    syncResizeObservation(doc, state, el)
    syncGlobalObservers(doc, state)
  }

  function reactivate(el: AnchoredPositionElement) {
    const doc = elementDocuments.get(el)
    if (!doc) return
    const state = documentStates.get(doc)
    if (!state || !state.connectedAnchors.has(el) || state.anchors.has(el) || !state.intersectionObserver) return
    state.intersectionObserver.unobserve(el)
    state.intersectionObserver.observe(el)
  }

  return {
    observe,
    syncViewportAnchor: syncViewport,
    deactivateAnchor: deactivate,
    reactivateAnchor: reactivate,
  }
})()

export default class AnchoredPositionElement extends HTMLElement implements PositionSettings {
  get align(): AnchorAlignment {
    const value = this.getAttribute('align')
    if (value === 'center' || value === 'end') return value
    return 'start'
  }

  set align(value: AnchorAlignment) {
    this.setAttribute('align', `${value}`)
  }

  get side(): AnchorSide {
    const value = this.getAttribute('side')
    if (
      value === 'inside-top' ||
      value === 'inside-bottom' ||
      value === 'inside-left' ||
      value === 'inside-right' ||
      value === 'inside-center' ||
      value === 'outside-top' ||
      value === 'outside-left' ||
      value === 'outside-right'
    ) {
      return value
    }
    return 'outside-bottom'
  }

  set side(value: AnchorSide) {
    this.setAttribute('side', `${value}`)
  }

  get anchorOffset(): number {
    const alias = this.getAttribute('anchor-offset')
    if (alias === 'spacious' || alias === '8') return 8
    return 4
  }

  set anchorOffset(value: number | 'normal' | 'spacious') {
    this.setAttribute('anchor-offset', `${value}`)
  }

  get anchor() {
    return this.getAttribute('anchor') || ''
  }

  set anchor(value: string) {
    this.setAttribute('anchor', `${value}`)
  }

  #anchorElement: HTMLElement | null = null
  get anchorElement(): HTMLElement | null {
    if (this.#anchorElement) return this.#anchorElement
    const idRef = this.anchor
    if (!idRef) return null
    return this.ownerDocument.getElementById(idRef)
  }

  set anchorElement(value: HTMLElement | null) {
    this.#anchorElement = value
    if (!this.#anchorElement) {
      this.removeAttribute('anchor')
    }
    this.#observeLayout()
  }

  get alignmentOffset(): number {
    return Number(this.getAttribute('alignment-offset'))
  }

  set alignmentOffset(value: number) {
    this.setAttribute('alignment-offset', `${value}`)
  }

  get allowOutOfBounds() {
    return this.hasAttribute('allow-out-of-bounds')
  }

  set allowOutOfBounds(value: boolean) {
    this.toggleAttribute('allow-out-of-bounds', value)
  }

  get displayInViewport() {
    return this.hasAttribute('display-in-viewport')
  }

  set displayInViewport(value: boolean) {
    this.toggleAttribute('display-in-viewport', value)
  }

  #stopObserving: (() => void) | undefined
  #beforeToggle = (event: Event) => {
    if ((event as ToggleEvent).newState === 'closed') {
      cancelAnimationFrame(this.#animationFrame)
      deactivateAnchor(this)
      this.#resizeObserver?.disconnect()
      this.#observedElements.clear()
      this.#activeOptionState = null
      return
    }
    reactivateAnchor(this)
    this.update()
  }

  connectedCallback() {
    this.addEventListener('beforetoggle', this.#beforeToggle)
    // eslint-disable-next-line github/prefer-observers
    this.addEventListener('scroll', this.#rememberActiveOption)
    this.#stopObserving = updateWhenVisible(this)
    if (!this.hasAttribute('popover') || isPopoverOpen(this)) {
      this.update()
    }
  }

  disconnectedCallback() {
    this.#stopObserving?.()
    this.#stopObserving = undefined
    this.#mutationObserver?.disconnect()
    this.#resizeObserver?.disconnect()
    this.#observedElements.clear()
    this.#observedAnchor = null
    this.removeEventListener('beforetoggle', this.#beforeToggle)
    this.removeEventListener('scroll', this.#rememberActiveOption)
    cancelAnimationFrame(this.#animationFrame)
    this.#activeOptionState = null
  }

  static observedAttributes = [
    'align',
    'side',
    'anchor',
    'alignment-offset',
    'allow-out-of-bounds',
    'display-in-viewport',
  ]
  attributeChangedCallback(name: string) {
    if (!this.isConnected) return
    if (name === 'display-in-viewport') {
      syncViewportAnchor(this)
    }
    if (!this.displayInViewport) {
      this.#mutationObserver?.disconnect()
      this.#observedAnchor = null
      this.#activeOptionState = null
    }
    this.#observeLayout()
    if (!this.hasAttribute('popover') || isPopoverOpen(this)) {
      this.update()
    }
  }

  #getPositionInViewport(anchor: HTMLElement, viewport: DOMRect) {
    const settings: PositionSettings = {
      side: this.side,
      align: this.align,
      anchorOffset: this.anchorOffset,
      alignmentOffset: this.alignmentOffset,
      allowOutOfBounds: true,
    }
    let position = getAnchoredPosition(this, anchor, settings)
    const anchorRect = anchor.getBoundingClientRect()
    if (
      anchorRect.bottom <= viewport.top ||
      anchorRect.top >= viewport.bottom ||
      anchorRect.right <= viewport.left ||
      anchorRect.left >= viewport.right
    ) {
      return position
    }
    // The library returns parent-relative coordinates, even for DOMRect anchors.
    const origin = getAnchoredPosition(this, viewport, {
      side: 'inside-top',
      align: 'start',
      anchorOffset: 0,
      alignmentOffset: 0,
      allowOutOfBounds: true,
    })
    const {width, height} = this.getBoundingClientRect()
    const right = origin.left + viewport.width
    const bottom = origin.top + viewport.height
    for (const side of alternateSides[this.side] || []) {
      const vertical = position.anchorSide === 'outside-top' || position.anchorSide === 'outside-bottom'
      const fits = vertical
        ? position.top >= origin.top - pixelTolerance && position.top + height <= bottom + pixelTolerance
        : position.left >= origin.left - pixelTolerance && position.left + width <= right + pixelTolerance
      if (fits) break
      position = getAnchoredPosition(this, anchor, {...settings, side})
    }
    for (const align of alternateAlignments[this.align]) {
      if (position.left >= origin.left - pixelTolerance && position.left + width <= right + pixelTolerance) break
      position = getAnchoredPosition(this, anchor, {...settings, side: position.anchorSide, align})
    }
    return {
      top: Math.max(origin.top, Math.min(position.top, bottom - height)),
      left: Math.max(origin.left, Math.min(position.left, right - width)),
    }
  }

  #animationFrame: ReturnType<typeof requestAnimationFrame>
  #activeOptionState: {
    id: string
    restore: boolean
    pendingSelection: boolean
    clientHeight: number
    scrollHeight: number
    scrollTop: number
    scrollLeft: number
    height: number
  } | null = null
  #mutationObserver: MutationObserver | null = null
  #observedAnchor: HTMLElement | null = null
  #resizeObserver: ResizeObserver | null = null
  #observedElements = new Set<HTMLElement>()

  #observeLayout() {
    const anchor = this.anchorElement
    if (!this.isConnected || !this.displayInViewport || !anchor || !isVisible(this)) {
      this.#resizeObserver?.disconnect()
      this.#observedElements.clear()
      return
    }
    this.#resizeObserver ||= new ResizeObserver(entries => {
      if (
        this.isConnected &&
        this.displayInViewport &&
        isVisible(this) &&
        entries.some(entry => this.#observedElements.has(entry.target as HTMLElement))
      ) {
        this.update()
      }
    })
    const elements = new Set([anchor, ...this.querySelectorAll<HTMLElement>('[role="option"], [data-no-result-found]')])
    for (const element of this.#observedElements) {
      if (!elements.has(element)) this.#resizeObserver.unobserve(element)
    }
    for (const element of elements) {
      if (!this.#observedElements.has(element)) this.#resizeObserver.observe(element, {box: 'border-box'})
    }
    this.#observedElements = elements
  }

  #getActiveOption() {
    const id = this.anchorElement?.getAttribute('aria-activedescendant')
    const option = id ? this.ownerDocument.getElementById(id) : null
    return option && this.contains(option) ? option : null
  }

  #getMinimumHeight() {
    const activeOption = this.#getActiveOption()
    let optionHeight = activeOption?.getBoundingClientRect().height ?? 0
    if (!activeOption) {
      for (const option of this.querySelectorAll<HTMLElement>('[role="option"], [data-no-result-found]')) {
        optionHeight = Math.max(optionHeight, option.getBoundingClientRect().height)
      }
    }
    const style = getComputedStyle(this)
    return (
      optionHeight +
      parseFloat(style.paddingTop) +
      parseFloat(style.paddingBottom) +
      parseFloat(style.borderTopWidth) +
      parseFloat(style.borderBottomWidth)
    )
  }

  #getActiveOptionState(allowPartial = false) {
    if (!this.isConnected || !this.displayInViewport || !isVisible(this)) return null
    const option = this.#getActiveOption()
    if (!option) return null
    const rect = option.getBoundingClientRect()
    const popup = this.getBoundingClientRect()
    const top = popup.top + this.clientTop
    const bottom = top + this.clientHeight
    const left = popup.left + this.clientLeft
    const restorePartial =
      allowPartial || (this.#activeOptionState?.id === option.id && this.#activeOptionState.restore)
    return {
      id: option.id,
      pendingSelection: false,
      clientHeight: this.clientHeight,
      scrollHeight: this.scrollHeight,
      scrollTop: this.scrollTop,
      scrollLeft: this.scrollLeft,
      height: rect.height,
      restore:
        this.clientHeight > 0 &&
        rect.height > 0 &&
        rect.width > 0 &&
        (rect.height > this.clientHeight + pixelTolerance
          ? restorePartial && rect.top < bottom && rect.bottom > top
          : rect.top >= top - pixelTolerance && rect.bottom <= bottom + pixelTolerance) &&
        rect.left >= left - pixelTolerance &&
        rect.right <= left + this.clientWidth + pixelTolerance,
    }
  }

  #rememberActiveOption = () => {
    const state = this.#getActiveOptionState()
    const previous = this.#activeOptionState
    const maxScrollTop = state ? Math.max(0, state.scrollHeight - state.clientHeight) : 0
    // Reflow alone does not distinguish manual scrolling from a browser clamp.
    if (
      state &&
      previous &&
      state.id === previous.id &&
      state.scrollLeft === previous.scrollLeft &&
      (state.scrollTop === previous.scrollTop ||
        (previous.scrollTop > maxScrollTop && Math.abs(state.scrollTop - maxScrollTop) <= pixelTolerance))
    ) {
      return
    }
    this.#activeOptionState = state
  }

  update() {
    if (!this.isConnected) return
    cancelAnimationFrame(this.#animationFrame)

    this.#animationFrame = requestAnimationFrame(() => {
      const anchor = this.anchorElement
      const observedAnchor = this.displayInViewport ? anchor : null
      if (this.#observedAnchor !== observedAnchor) {
        this.#mutationObserver?.disconnect()
        this.#observedAnchor = observedAnchor
        this.#activeOptionState = null
        if (observedAnchor) {
          this.#mutationObserver ||= new MutationObserver(records => {
            const previousId = this.#activeOptionState?.id
            this.#rememberActiveOption()
            if (
              this.#activeOptionState &&
              this.#activeOptionState.id !== previousId &&
              records.some(record => record.type === 'attributes')
            ) {
              this.#activeOptionState.restore = this.#getActiveOptionState(true)?.restore ?? false
              this.#activeOptionState.pendingSelection = true
            }
            if (records.some(record => record.type !== 'attributes')) {
              this.#observeLayout()
            }
            if (this.displayInViewport && isVisible(this)) this.update()
          })
          this.#mutationObserver.observe(observedAnchor, {
            attributes: true,
            attributeFilter: ['aria-activedescendant'],
          })
          this.#mutationObserver.observe(this, {childList: true, characterData: true, subtree: true})
        }
      }
      this.#observeLayout()
      this.#rememberActiveOption()
      const previousActiveOption = this.#activeOptionState
      const visualViewport = this.ownerDocument.defaultView?.visualViewport
      const viewport = new DOMRect(
        visualViewport?.offsetLeft ?? 0,
        visualViewport?.offsetTop ?? 0,
        visualViewport?.width ?? this.ownerDocument.documentElement.clientWidth,
        visualViewport?.height ?? this.ownerDocument.documentElement.clientHeight,
      )
      this.classList.toggle('not-anchored', !anchor)
      if (anchor && this.displayInViewport && !this.allowOutOfBounds) {
        // Constrain the width before measuring options and choosing a fitting side.
        const anchorRect = anchor.getBoundingClientRect()
        const scrollTop = this.scrollTop
        this.style.setProperty('--anchored-position-available-width', `${viewport.width}px`)
        const availableHeight = Math.min(
          viewport.height,
          Math.max(
            anchorRect.top - viewport.top - this.anchorOffset,
            viewport.bottom - anchorRect.bottom - this.anchorOffset,
            0,
          ),
        )
        this.style.setProperty('--anchored-position-available-height', `${availableHeight}px`)
        const horizontalSpace = Math.max(
          anchorRect.left - viewport.left - this.anchorOffset,
          viewport.right - anchorRect.right - this.anchorOffset,
        )
        const heightDeficit = this.#getMinimumHeight() - this.getBoundingClientRect().height
        if (heightDeficit > pixelTolerance) {
          const minWidth = parseFloat(getComputedStyle(this).minWidth) || 0
          if (horizontalSpace >= minWidth) {
            this.style.setProperty(
              '--anchored-position-available-width',
              `${Math.min(viewport.width, horizontalSpace)}px`,
            )
          }
          this.style.setProperty('--anchored-position-available-height', `${viewport.height}px`)
          const candidate = this.getBoundingClientRect()
          // If neither candidate fits, keep the one that clips less content.
          if (
            candidate.width > horizontalSpace + pixelTolerance ||
            this.#getMinimumHeight() - candidate.height >= heightDeficit
          ) {
            this.style.setProperty('--anchored-position-available-width', `${viewport.width}px`)
            this.style.setProperty('--anchored-position-available-height', `${availableHeight}px`)
          }
        }
        // Measuring the configured width must not change the results' scroll position.
        this.scrollTop = scrollTop
      } else {
        this.style.removeProperty('--anchored-position-available-width')
        this.style.removeProperty('--anchored-position-available-height')
      }
      if (anchor) {
        const {left, top} =
          this.displayInViewport && !this.allowOutOfBounds
            ? this.#getPositionInViewport(anchor, viewport)
            : getAnchoredPosition(this, anchor, this)
        this.style.top = `${top}px`
        this.style.left = `${left}px`
        this.style.bottom = 'auto'
        this.style.right = 'auto'
        const clientHeight = this.clientHeight
        const activeOption = this.#getActiveOption()
        if (
          this.displayInViewport &&
          clientHeight > 0 &&
          activeOption &&
          (previousActiveOption?.restore || previousActiveOption?.pendingSelection) &&
          activeOption.id === previousActiveOption.id
        ) {
          const topEdge = this.getBoundingClientRect().top + this.clientTop
          const bottomEdge = topEdge + clientHeight
          const activeRect = activeOption.getBoundingClientRect()
          if (activeRect.height <= clientHeight + pixelTolerance) {
            if (activeRect.top < topEdge) {
              this.scrollTop += activeRect.top - topEdge
            } else if (activeRect.bottom > bottomEdge) {
              this.scrollTop += activeRect.bottom - bottomEdge
            }
          } else if (previousActiveOption.restore && (activeRect.bottom <= topEdge || activeRect.top >= bottomEdge)) {
            this.scrollTop += activeRect.top - topEdge
          }
        }
        const state = this.#getActiveOptionState()
        if (
          state &&
          previousActiveOption?.restore &&
          state.id === previousActiveOption.id &&
          state.height > state.clientHeight + pixelTolerance
        ) {
          state.restore = true
        }
        this.#activeOptionState = state
      } else {
        this.style.top = '0'
        this.style.left = '0'
        this.style.bottom = '0'
        this.style.right = '0'
        this.#activeOptionState = null
      }
    })
  }
}

if (!customElements.get('anchored-position')) {
  window.AnchoredPositionElement = AnchoredPositionElement
  customElements.define('anchored-position', AnchoredPositionElement)
}

declare global {
  interface Window {
    AnchoredPositionElement: typeof AnchoredPositionElement
  }
}

// All themes prefixes each copy's IDs with its theme (see ApplicationHelper#preview_for_theme).
// Give content that include-fragment loads later the same prefix, so its references stay in that theme.
document.addEventListener(
  'include-fragment-replace',
  event => {
    const wrap = (event.target as Element).closest('[data-preview-theme]')
    const references = wrap
      ?.closest('[data-preview-id-references]')
      ?.getAttribute('data-preview-id-references')
      ?.split(' ')
    if (!wrap || !references) return

    const prefix = `${wrap.getAttribute('data-preview-theme')}-`
    const {fragment} = (event as CustomEvent<{fragment: DocumentFragment}>).detail
    const loaded = new Set(Array.from(fragment.querySelectorAll('[id]'), element => element.id))
    // Loaded content can also refer back to this theme's existing elements, such as a menu's trigger.
    const scope = (id: string) => (loaded.has(id) || document.getElementById(prefix + id) ? prefix + id : id)

    for (const element of fragment.querySelectorAll('*')) {
      for (const attribute of Array.from(element.attributes)) {
        if (attribute.name === 'id') {
          attribute.value = prefix + attribute.value
        } else if (attribute.name === 'href' && attribute.value.startsWith('#')) {
          attribute.value = `#${scope(attribute.value.slice(1))}`
        } else if (references.includes(attribute.name)) {
          attribute.value = attribute.value.replace(/\S+/g, scope)
        }
      }
    }
  },
  // include-fragment-replace doesn't bubble.
  {capture: true},
)

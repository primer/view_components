---
"@primer/view-components": patch
---

Optimize `<tool-tip>` and `<anchored-position>` runtime overhead by sharing tooltip stylesheets and document event listeners, guarding closed-tooltip focus/key handlers, skipping eager updates for closed `<anchored-position popover>` elements, and detaching global scroll/resize observers when no anchors are active.

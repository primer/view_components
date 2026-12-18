---
"@primer/view-components": patch
---

`ActionBarElement` skips redundant DOM writes and the focus zone rebuild when an update doesn't change which items are visible. This removes the second focus zone rebuild each action bar did on page load and on every resize or scroll back into view that didn't change overflow. Keyboard navigation now keeps the last focused item when such an update happens, instead of resetting to the first item.

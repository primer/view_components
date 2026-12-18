# Alpha component deprecations

These components still render, but they no longer receive new features. None has a drop-in replacement. Use these options to move off them before removal.

## TreeView and FileTreeView

The deprecation includes the nodes and other subcomponents of both trees. If users only need to browse links, use nested lists of links. If users need an interactive tree, preserve keyboard navigation, focus, and selection when you migrate.

## SkeletonBox

If the placeholder only shows that content is loading, use `Primer::Beta::Spinner`. If the placeholder also reserves space, keep that space in the surrounding layout.

## ButtonMarketing

Use `Primer::Beta::Button` if you do not need the marketing styles. Check the `scheme` and `size` options because they do not have a one-to-one mapping.

## FormButton, MultiInput, and SubmitButton

Only the standalone `Primer::Alpha` components are deprecated. The `button`, `multi`, and `submit` methods in the Primer forms DSL are not deprecated. Use those methods inside a Primer form. For a standalone button, use `Primer::Beta::Button` with `type: :button` or `type: :submit` as appropriate.

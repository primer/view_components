---
title: Linting
---

Primer ViewComponents uses [Herb](https://herb-tools.dev) for HTML and ERB syntax, formatting, accessibility, deprecation, and component-migration checks.

## Linting this repository

Install JavaScript dependencies with `npm ci`, then run:

```sh
npm run lint:herb
npm run lint:herb:fix
npm run test:herb-rules
```

`.herb.yml` explicitly enables the rules used by this repository. New Herb rules are not enabled automatically. CI runs both the Herb rule tests and the whole-repository linter.

## Using Primer's custom rules

The custom rules are published from the `@primer/view-components/herb-rules` package subpath. Install Herb alongside the Primer ViewComponents package in the consuming application's development dependencies:

```sh
npm install --save-dev @herb-tools/linter
```

Add a local adapter under `.herb/rules/` so Herb can discover a rule. Herb expects one default-exported rule class per adapter:

```js
import {customRules} from '@primer/view-components/herb-rules'

export default customRules.ButtonComponentMigrationCounter
```

Enable the rule by its configured name in `.herb.yml`:

```yaml
linter:
  rules:
    primer-button-component-migration:
      enabled: true
```

The repository includes adapters for all Primer migration rules. Choose and enable only the rules appropriate for the consuming application.

Custom deprecations for Herb belong in `lib/primer/deprecations.yml`; see the deprecation guide for its format. Use Herb's `include` and `exclude` configuration to scope rules. Implement custom Ruby match patterns as local Herb rules.

## Writing a rule

Implement a Herb `ParserRule` or `SourceRule` in `herb/`, export it from `herb/rules.mjs`, add a `.herb/rules/` adapter, and cover its diagnostics and any autofix with a test under `test/herb/`. Keep custom rules opt-in for downstream applications and use stable rule names in `.herb.yml` and `herb:disable` comments.

Rules that analyze Ruby inside ERB should use Herb's parsed ERB/Ruby representation when possible; avoid broad source-text matches that can misidentify comments, strings, or dynamic values. Keep transformations conservative and preserve unhandled markup rather than guessing how to map HTML attributes to component arguments.

Use file-scoped suppressions to track existing migration debt:

```erb
<%# herb:disable primer-deprecated-components 2 %>
```

The count baselines the current number of offenses for that rule in the file. Herb reports when the count drifts; `herb-disable-comment-out-of-date` must remain enabled so adding new offenses does not silently grow the baseline. Use line-scoped `herb:disable rule-name` comments for a small, intentional exception.

## RuboCop

To use Primer's custom cops, inherit the gem configuration in `.rubocop.yml`:

```yaml
inherit_gem:
  primer_view_components: lib/rubocop/config/default.yml
```

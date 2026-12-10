# Updating components

Our approach to making API changes and deprecations is heavily guided by a component’s usage in the [github.com codebase](https://github.com/github/github) and your confidence in the scope of your changes.

If making a breaking change to a component’s API will require none or only a few updates in github.com then it is okay to release the breaking change and include any required updates in the pull request for upgrading the Primer ViewComponents library in github.com (we haven’t established a process for communicating these yet but make sure they’re detailed in your pull request).

If the change requires a lot of updates or you’re unsure of the consequences of the change it’s best to follow the deprecation process:

1. Make the changes without effecting existing functionality

   For significant changes consider the [component lifecycle](https://primer.style/design/guides/component-lifecycle) criteria; if the changes qualify the component for the next maturity level it’s much easier to introduce, for example, a new Beta component and deprecate the Alpha component than maintaining both APIs in a single component. This also makes it easier to identify which cases have been migrated.

2. Mark old functionality as deprecated

   For arguments add `DEPRECATED` before the YARD argument description, for components update the `status` value to `:deprecated`.

3. Add or update a Herb rule to detect uses of old functionality

   Herb supports custom rules and safe autofixes to find and migrate old functionality. [See our linting guide for details on how to write rules](./linting.md).

4. Make a release and upgrade the Primer ViewComponents library in github.com
5. Migrate uses in github.com to new functionality

   To run the Herb linter with Primer's custom rules:

   ```bash
   npm run lint:herb -- app/views app/components app/packages
   ```

   Enable a migration rule in `.herb.yml` and use `npm run lint:herb:fix` for supported fixes.

   If the migrations result in a lot of changes it’s best to split them up into multiple pull requests. [Here’s an example script for drafting pull requests by codeowners](https://github.com/primer/view_components/pull/972#discussion_r784217378).

6. Remove old functionality

   Deprecated arguments can be removed as soon as they’re no longer used in github.com. If the status has changed the old component can be removed after one month [TBC].

7. Make a release and upgrade the Primer ViewComponents library in github.com

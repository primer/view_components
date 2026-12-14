# Setup

The easiest way to get started contributing to Primer ViewComponents is with [Codespaces](https://github.com/features/codespaces), Codespace environments come fully set up for development.

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/primer/view_components?quickstart=1)

You can use Lookbook entirely in your browser. You do not need to install VS Code or set up Ruby locally.

Open the codespace in your browser to start Lookbook automatically. If the preview does not open, select **Open in Browser** for port **4000** in the **Ports** tab.

If GitHub tries to open desktop VS Code, visit [Your codespaces](https://github.com/codespaces). Open the codespace's **...** menu, select **Open in**, then **Open in Browser**.

To test a pull request, select **Code** on the pull request, then **Codespaces**, then create a codespace on its branch.

To share the preview, change the visibility of port 4000 in the **Ports** tab.

If Lookbook does not start, check `log/codespaces-lookbook.log` for the startup error.

In a devcontainer, use `script/dev --debug` to run Rails interactively. The script manages Overmind options for Lookbook.

## Setup for local development

1. Clone `git@github.com:primer/view_components.git`
2. Install [Overmind](https://github.com/DarthSim/overmind)
3. Run `script/setup` to install dependencies
4. Run `script/dev`, this will run the Lookbook on [localhost:4000](localhost:4000)

### Lookbook

[Lookbook](https://github.com/ViewComponent/lookbook) is a native ViewComponent alternative to Storybook, that works off of ViewComponent preivews and yarddoc.

#### How to run

Starting from view_components root directory

1. `script/setup` - Setups up the whole project, but also bundle installs dependencies for the demo app.
2. Change directory to `/demo/` and run `bin/dev` - Runs the rails server for lookbook.
3. Visit [http://127.0.0.1:4000/](http://127.0.0.1:4000/).

Give each element a unique ID within a preview, including grouped examples. In **All themes**, the layout prefixes IDs and their local references for each theme. Content that `include-fragment` loads later gets the same prefix. Single-theme previews keep the original IDs.

Use element-relative lookups in preview scripts. If a script needs IDs, put them in a space-separated `data-preview-ids` attribute on the script, or on the element for an inline event handler. Read `document.currentScript.dataset.previewIds`, or `this.dataset.previewIds` in the handler, instead of hard-coding IDs in JavaScript.

## Running tests

Before running tests make sure you run `bundle exec rake docs:preview`, this will build all the code examples used for accessibility and system tests.

* `script/test` runs the full test suite
* `script/test <file>` runs all the tests in one file
* `script/test <file>:<line>` runs the test defined on the specified line of a file
* `script/test '<glob>'` runs tests in all the files matching the glob

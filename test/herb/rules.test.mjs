import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
import {mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs'
import {join} from 'node:path'
import test from 'node:test'
import {fileURLToPath} from 'node:url'
import {customRules} from '../../herb/rules.mjs'

const root = fileURLToPath(new URL('../../', import.meta.url))
const herbLint = join(root, 'node_modules/.bin/herb-lint')

function lint(ruleName, source) {
  const directory = mkdtempSync(join(root, 'test/herb/fixture-'))
  const file = join(directory, 'fixture.html.erb')

  try {
    writeFileSync(file, source)
    const result = spawnSync(herbLint, ['--only', ruleName, '--json', file], {
      cwd: root,
      encoding: 'utf8',
    })

    return {status: result.status, output: JSON.parse(result.stdout)}
  } finally {
    rmSync(directory, {recursive: true, force: true})
  }
}

function autofix(ruleName, source) {
  const rule = new customRules[ruleName]()
  const offense = rule.check(source).find(candidate => candidate.autofixContext)
  return offense ? rule.autofix(offense, source) : null
}

function lintAndFix(ruleName, source) {
  const directory = mkdtempSync(join(root, 'test/herb/fixture-'))
  const file = join(directory, 'fixture.html.erb')

  try {
    writeFileSync(file, source)
    const result = spawnSync(herbLint, ['--only', ruleName, '--fix', file], {
      cwd: root,
      encoding: 'utf8',
    })

    return {status: result.status, source: readFileSync(file, 'utf8')}
  } finally {
    rmSync(directory, {recursive: true, force: true})
  }
}

test('detects legacy button markup with an ERB class interpolation', () => {
  const result = lint('primer-button-component-migration', '<a class="btn <%= @button_classes %>">Save</a>')

  assert.equal(result.status, 1)
  assert.equal(result.output.offenses.length, 1)
  assert.match(result.output.offenses[0].message, /Primer::Beta::Button/)
})

test('prefers the close button rule over the generic button rule', () => {
  const source = '<button class="btn close-button">Close</button>'

  assert.equal(lint('primer-button-component-migration', source).output.offenses.length, 0)
  assert.equal(lint('primer-close-button-component-migration', source).output.offenses.length, 1)
})

test('detects deprecated components from the published component status data', () => {
  const offenses = new customRules.DeprecatedComponentsCounter().check('<%= render Primer::BlankslateComponent.new %>')

  assert.equal(offenses.length, 1)
  assert.match(offenses[0].message, /deprecated/)
})

test('merges application deprecations into the Herb rule without changing the Ruby registry', () => {
  const directory = mkdtempSync(join(root, 'test/herb/fixture-'))
  const deprecationsDirectory = join(directory, 'lib/primer')

  try {
    mkdirSync(deprecationsDirectory, {recursive: true})
    writeFileSync(
      join(deprecationsDirectory, 'deprecations.yml'),
      'deprecations:\n  - component: "Custom::DeprecatedComponent"\n    autocorrect: false\n    replacement: "Custom::Replacement"\n',
    )

    const source = '<%= render Custom::DeprecatedComponent.new %>'
    const offenses = new customRules.DeprecatedComponentsCounter().check(source, {projectPath: directory})

    assert.equal(offenses.length, 1)
    assert.match(offenses[0].message, /Custom::Replacement/)
  } finally {
    rmSync(directory, {recursive: true, force: true})
  }
})

test('detects deprecated component markup and Ruby tag syntax', () => {
  const html = lint('primer-details-menu-migration', '<details-menu></details-menu>')
  const ruby = lint('primer-details-menu-migration', '<%= content_tag(:div, tag: :"details-menu") %>')

  assert.equal(html.output.offenses.length, 1)
  assert.equal(ruby.output.offenses.length, 1)
})

test('matches deprecated Ruby APIs by syntax rather than substring', () => {
  const deprecatedComponents = new customRules.DeprecatedComponentsCounter().check(
    '<%= "Primer::BlankslateComponent" %><%= render Primer::BlankslateComponent.new %>',
  )
  const truncate = new customRules.TruncateComponent()
  const deprecatedTruncate = truncate.check('<%= Primer::Truncate.new %>')
  const unrelatedTruncate = truncate.check('<%= Primer::TruncateHelper.new %>')

  assert.equal(deprecatedComponents.length, 1)
  assert.equal(deprecatedTruncate.length, 1)
  assert.equal(unrelatedTruncate.length, 0)
})

test('detects deprecated Flash arguments on Flash constructors, including ERB blocks', () => {
  const rule = new customRules.MigrateDeprecatedFlashArguments()
  const unrelated = rule.check('<%= [Primer::Beta::Flash.new, another_call(spacious: true)] %>')
  const block = rule.check('<%= render Primer::Beta::Flash.new(spacious: true) do %>Flash<% end %>')

  assert.equal(unrelated.length, 0)
  assert.equal(block.length, 1)
})

test('matches Ruby migration arguments without matching similar strings or names', () => {
  assert.equal(
    lint('primer-details-menu-migration', '<%= component(tag: :"details-menu") %>').output.offenses.length,
    1,
  )
  assert.equal(
    lint('primer-details-menu-migration', '<%= component(tag: :"other-details-menu") %>').output.offenses.length,
    0,
  )
  assert.equal(lint('primer-tooltipped-migration', '<%= component(classes: "tooltipped") %>').output.offenses.length, 1)
  assert.equal(
    lint('primer-tooltipped-migration', '<%= component(classes: "not-tooltipped") %>').output.offenses.length,
    0,
  )
})

test('does not interpret an unrelated attribute as a component class', () => {
  const offenses = new customRules.FlashMigrationCounter().check('<div data-class="flash">Content</div>')
  const classInTitle = new customRules.FlashMigrationCounter().check(`<div title='class="flash"'>Content</div>`)

  assert.equal(offenses.length, 0)
  assert.equal(classInTitle.length, 0)
})

test('supports Herb autofixes with exact source ranges', () => {
  const Rule = customRules.SuperInComponentTemplates
  const rule = new Rule()
  const source = 'before <% super %> after'
  const [offense] = rule.check(source)

  assert.ok(offense)
  assert.equal(rule.autofix(offense, source), 'before <% render_parent %> after')
})

test('parses quoted greater-than signs in component opening tags', () => {
  const prefix = '😀 before '
  const source = `${prefix}<span class="Label" title="1 > 0">Label</span>`

  assert.equal(
    autofix('LabelComponentMigrationCounter', source),
    `${prefix}<%= render Primer::Beta::Label.new(title: "1 > 0") do %>Label<% end %>`,
  )
})

test('uses parsed attributes for component classes and selector expressions', () => {
  assert.equal(
    autofix('LabelComponentMigrationCounter', `<span class="Label" title="class='flash'">Text</span>`),
    `<%= render Primer::Beta::Label.new(title: "class='flash'") do %>Text<% end %>`,
  )
  assert.equal(
    autofix('LabelComponentMigrationCounter', `<span class="Label" <%= test_selector("O'Reilly") %>>Text</span>`),
    `<%= render Primer::Beta::Label.new(test_selector: "O'Reilly") do %>Text<% end %>`,
  )
  assert.equal(
    autofix('LabelComponentMigrationCounter', `<span class="Label" title="<%= test_selector('name') %>">Text</span>`),
    `<%= render Primer::Beta::Label.new(title: test_selector('name')) do %>Text<% end %>`,
  )
})

test('escapes literal Ruby interpolation in converted strings', () => {
  assert.equal(
    autofix(
      'LabelComponentMigrationCounter',
      '<span class="Label custom-#{name}" title="#{name} #@name #$global">Label</span>',
    ),
    '<%= render Primer::Beta::Label.new(classes: "custom-\\#{name}", title: "\\#{name} \\#@name \\#$global") do %>Label<% end %>',
  )
  assert.equal(
    autofix(
      'IncludeFragmentComponentMigrationCounter',
      '<include-fragment src="path-#{name}-<%= resource_id %>">Content</include-fragment>',
    ),
    '<%= render Primer::Alpha::IncludeFragment.new(src: "path-\\#{name}-#{ resource_id }") do %>Content<% end %>',
  )
})

test('leaves non-output ERB in component attributes diagnostic-only', () => {
  const source =
    '<include-fragment src="<% if admin? %>/admin<% else %>/public<% end %>" aria-label="Load">Content</include-fragment>'
  const [offense] = new customRules.IncludeFragmentComponentMigrationCounter().check(source)

  assert.ok(offense)
  assert.equal(offense.autofixContext, undefined)
})

test('rewrites only Ruby super calls', () => {
  const source = '<%= "super"; :super; # super\n super %>'
  const [offense] = new customRules.SuperInComponentTemplates().check(source)

  assert.ok(offense)
  assert.equal(
    new customRules.SuperInComponentTemplates().autofix(offense, source),
    '<%= "super"; :super; # super\n render_parent %>',
  )
  assert.equal(new customRules.SuperInComponentTemplates().check('<%= "super"; :super %>').length, 0)
  assert.equal(new customRules.SuperInComponentTemplates().check('<% super("super") %>').length, 0)

  const nestedSource = '<% if visible? %><%= super %><% end %>'
  const [nestedOffense] = new customRules.SuperInComponentTemplates().check(nestedSource)
  assert.ok(nestedOffense)
  assert.equal(
    new customRules.SuperInComponentTemplates().autofix(nestedOffense, nestedSource),
    '<% if visible? %><%= render_parent %><% end %>',
  )
})

test('rewrites only IconButton constructor receivers and preserves box calls', () => {
  const source = '<%= "Primer::IconButton"; Primer::IconButtonGroup.new; Primer::IconButton.new %>'
  const [offense] = new customRules.IconButtonComponent().check(source)

  assert.ok(offense)
  assert.equal(
    new customRules.IconButtonComponent().autofix(offense, source),
    '<%= "Primer::IconButton"; Primer::IconButtonGroup.new; Primer::Beta::IconButton.new %>',
  )

  const blockSource = '<%= render Primer::IconButton.new do %>Icon<% end %>'
  const [blockOffense] = new customRules.IconButtonComponent().check(blockSource)
  assert.ok(blockOffense)
  assert.equal(
    new customRules.IconButtonComponent().autofix(blockOffense, blockSource),
    '<%= render Primer::Beta::IconButton.new do %>Icon<% end %>',
  )

  const withBox = '<%= Primer::IconButton.new(icon: :x, box: true) %>'
  const [boxOffense] = new customRules.IconButtonComponent().check(withBox)
  assert.ok(boxOffense)
  assert.equal(boxOffense.autofixContext, undefined)
})

test('decodes HTML character references in converted attributes', () => {
  assert.equal(
    autofix(
      'IncludeFragmentComponentMigrationCounter',
      '<include-fragment src="/path?a=1&amp;b=2">Content</include-fragment>',
    ),
    '<%= render Primer::Alpha::IncludeFragment.new(src: "/path?a=1&b=2") do %>Content<% end %>',
  )
  assert.equal(
    autofix(
      'IncludeFragmentComponentMigrationCounter',
      '<include-fragment src="/path?a=1&amp;b=#{name}-<%= resource_id %>">Content</include-fragment>',
    ),
    '<%= render Primer::Alpha::IncludeFragment.new(src: "/path?a=1&b=\\#{name}-#{ resource_id }") do %>Content<% end %>',
  )
})

test('leaves unsupported Label tags diagnostic-only', () => {
  const source = '<strong class="Label">Text</strong>'
  const [offense] = new customRules.LabelComponentMigrationCounter().check(source)

  assert.ok(offense)
  assert.equal(offense.autofixContext, undefined)
})

test('preserves classes not consumed by a ClipboardCopy migration', () => {
  assert.equal(
    autofix(
      'ClipboardCopyComponentMigrationCounter',
      '<clipboard-copy class="btn btn-sm" value="x" aria-label="Copy">Copy</clipboard-copy>',
    ),
    '<%= render Primer::Beta::ClipboardCopy.new(classes: "btn btn-sm", value: "x", "aria-label": "Copy") do %>Copy<% end %>',
  )
})

test('preserves a failed CloseButton argument conversion when adding an icon label', () => {
  const source = '<button class="close-button" id="dismiss"><%= octicon(:x, "aria-label": "Close") %></button>'
  const [offense] = new customRules.CloseButtonComponentMigrationCounter().check(source)

  assert.ok(offense)
  assert.equal(offense.autofixContext, undefined)
})

test('reports ClipboardCopy elements even when required conversion arguments are missing', () => {
  for (const source of [
    '<clipboard-copy value="x">Copy</clipboard-copy>',
    '<clipboard-copy aria-label="Copy">Copy</clipboard-copy>',
  ]) {
    const [offense] = new customRules.ClipboardCopyComponentMigrationCounter().check(source)
    assert.ok(offense)
    assert.equal(offense.autofixContext, undefined)
  }
})

test('limits two-column layout detection to its own children and widths', () => {
  const rule = new customRules.TwoColumnLayoutMigrationCounter()
  const valid = '<div class="container-xl"><div class="col-3"></div><div class="col-9"></div></div>'

  assert.equal(rule.check(`${valid}${valid}`).length, 2)
  assert.equal(
    rule.check(
      '<div class="container-xl"></div><div class="container-xl"><div class="col-3"></div><div class="col-9"></div></div>',
    ).length,
    1,
  )
  assert.equal(
    rule.check('<div class="container-xl"><div class="col-5"></div><div class="col-7"></div></div>').length,
    0,
  )
  assert.equal(
    rule.check(
      '<div class="container-xl"><div class="d-flex"><div class="col-md-3"></div><div class="col-md-9"></div></div></div>',
    ).length,
    1,
  )
})

test('allows literal angle brackets in Flash text while keeping markup diagnostic-only', () => {
  assert.equal(
    autofix('FlashMigrationCounter', '<div class="flash">1 &lt; 2 > 0</div>'),
    '<%= render Primer::Alpha::Banner.new do %>1 &lt; 2 > 0<% end %>',
  )
  assert.equal(autofix('FlashMigrationCounter', '<div class="flash"><span>Markup</span></div>'), null)
})

test('parses CloseButton icon labels without rejecting apostrophes', () => {
  assert.equal(
    autofix(
      'CloseButtonComponentMigrationCounter',
      `<button class="close-button"><%= octicon(:x, aria: {label: "Don't close"}) %></button>`,
    ),
    `<%= render Primer::Beta::CloseButton.new("aria-label": "Don't close") %>`,
  )
})

test('maps safe legacy component markup to equivalent Herb autofixes', () => {
  assert.equal(
    autofix('ButtonComponentMigrationCounter', '<button class="btn" disabled type="submit">Save</button>'),
    '<%= render Primer::Beta::Button.new(disabled: true, type: :submit) do %>Save<% end %>',
  )
  assert.equal(
    autofix('ButtonComponentMigrationCounter', '<a class="btn-link">Continue</a>'),
    '<%= render Primer::Beta::Button.new(tag: :a, scheme: :link) do %>Continue<% end %>',
  )
  assert.equal(
    autofix('ButtonComponentMigrationCounter', '<button class="btn btn-sm btn-primary">Save</button>'),
    '<%= render Primer::Beta::Button.new(size: :small, scheme: :primary) do %>Save<% end %>',
  )
  assert.equal(
    autofix('LabelComponentMigrationCounter', '<span class="Label Label--large Label--primary">Label</span>'),
    '<%= render Primer::Beta::Label.new(size: :large, scheme: :primary) do %>Label<% end %>',
  )
  assert.equal(
    autofix('FlashMigrationCounter', '<div class="flash flash-warn flash-full">Flash</div>'),
    '<%= render Primer::Alpha::Banner.new(scheme: :warning, full: true) do %>Flash<% end %>',
  )
  assert.equal(
    autofix(
      'ClipboardCopyComponentMigrationCounter',
      '<clipboard-copy value="copy" aria-label="Copy">Copy</clipboard-copy>',
    ),
    '<%= render Primer::Beta::ClipboardCopy.new(value: "copy", "aria-label": "Copy") do %>Copy<% end %>',
  )
  assert.equal(
    autofix(
      'ClipboardCopyComponentMigrationCounter',
      '<clipboard-copy value="<%= clipboard_value %>" aria-label="Copy">Copy</clipboard-copy>',
    ),
    '<%= render Primer::Beta::ClipboardCopy.new(value: clipboard_value, "aria-label": "Copy") do %>Copy<% end %>',
  )
  assert.equal(
    autofix(
      'IncludeFragmentComponentMigrationCounter',
      '<include-fragment src="/path" loading="lazy">Content</include-fragment>',
    ),
    '<%= render Primer::Alpha::IncludeFragment.new(src: "/path", loading: "lazy") do %>Content<% end %>',
  )
  assert.equal(
    autofix(
      'IncludeFragmentComponentMigrationCounter',
      '<include-fragment src="path-<%= resource_id %>" loading="lazy">Content</include-fragment>',
    ),
    '<%= render Primer::Alpha::IncludeFragment.new(src: "path-#{ resource_id }", loading: "lazy") do %>Content<% end %>',
  )
  assert.equal(
    autofix(
      'IncludeFragmentComponentMigrationCounter',
      '<include-fragment src="path-<%= resource_id("record") %>" loading="lazy">Content</include-fragment>',
    ),
    '<%= render Primer::Alpha::IncludeFragment.new(src: "path-#{ resource_id("record") }", loading: "lazy") do %>Content<% end %>',
  )
  assert.equal(
    autofix(
      'IncludeFragmentComponentMigrationCounter',
      '<include-fragment class="custom" data-target="results">Content</include-fragment>',
    ),
    '<%= render Primer::Alpha::IncludeFragment.new(classes: "custom", "data-target": "results") do %>Content<% end %>',
  )
  assert.equal(
    autofix(
      'CloseButtonComponentMigrationCounter',
      '<button class="close-button" aria-label="Close"><%= octicon(:x) %></button>',
    ),
    '<%= render Primer::Beta::CloseButton.new("aria-label": "Close") %>',
  )
  assert.equal(
    autofix(
      'CloseButtonComponentMigrationCounter',
      '<button class="close-button"><%= primer_octicon(:x, aria: { label: "Close menu" }) %></button>',
    ),
    '<%= render Primer::Beta::CloseButton.new("aria-label": "Close menu") %>',
  )
})

test('refuses component autofixes for unsafe or unsupported markup', () => {
  assert.equal(autofix('ButtonComponentMigrationCounter', '<button class="btn" unknown="value">Save</button>'), null)
  assert.equal(autofix('FlashMigrationCounter', '<div class="flash"><span>Flash</span></div>'), null)
  assert.equal(autofix('FlashMigrationCounter', '<div class="flash">Flash <%= @message %></div>'), null)
  assert.equal(
    autofix('CloseButtonComponentMigrationCounter', '<button class="close-button"><%= octicon(:x) %></button>'),
    null,
  )
  assert.equal(
    autofix(
      'CloseButtonComponentMigrationCounter',
      '<button class="close-button" aria-label="Close"><%= octicon(:x, class: "custom") %></button>',
    ),
    null,
  )
  assert.equal(
    autofix('ButtonComponentMigrationCounter', '<button class="btn" <%= custom_attributes %>>Save</button>'),
    null,
  )
})

test('applies nested component conversions through Herb --fix', () => {
  const source = '<button class="btn"><button class="btn btn-primary">Save</button></button>'
  const result = lintAndFix('primer-button-component-migration', source)

  assert.equal(result.status, 0)
  assert.equal(
    result.source,
    '<%= render Primer::Beta::Button.new do %><%= render Primer::Beta::Button.new(scheme: :primary) do %>Save<% end %><% end %>',
  )

  const secondRun = lintAndFix('primer-button-component-migration', result.source)
  assert.equal(secondRun.status, 0)
  assert.equal(secondRun.source, result.source)
})

test('applies nested Label, ClipboardCopy, and IncludeFragment conversions', () => {
  const examples = [
    {
      rule: 'primer-label-component-migration',
      source: '<span class="Label Label--primary"><span class="Label Label--danger">Text</span></span>',
      expected:
        '<%= render Primer::Beta::Label.new(scheme: :primary) do %><%= render Primer::Beta::Label.new(scheme: :danger) do %>Text<% end %><% end %>',
    },
    {
      rule: 'primer-clipboard-copy-component-migration',
      source:
        '<clipboard-copy value="one" aria-label="Copy"><clipboard-copy value="two" aria-label="Copy">Text</clipboard-copy></clipboard-copy>',
      expected:
        '<%= render Primer::Beta::ClipboardCopy.new(value: "one", "aria-label": "Copy") do %><%= render Primer::Beta::ClipboardCopy.new(value: "two", "aria-label": "Copy") do %>Text<% end %><% end %>',
    },
    {
      rule: 'primer-include-fragment-component-migration',
      source: '<include-fragment src="/one"><include-fragment src="/two">Text</include-fragment></include-fragment>',
      expected:
        '<%= render Primer::Alpha::IncludeFragment.new(src: "/one") do %><%= render Primer::Alpha::IncludeFragment.new(src: "/two") do %>Text<% end %><% end %>',
    },
  ]

  for (const example of examples) {
    const result = lintAndFix(example.rule, example.source)
    assert.equal(result.status, 0)
    assert.equal(result.source, example.expected)
  }
})

test('preserves an unsafe parent while fixing a safe nested component', () => {
  const source = '<button class="btn" unsupported="value"><button class="btn btn-primary">Save</button></button>'
  const result = lintAndFix('primer-button-component-migration', source)

  assert.equal(result.status, 1)
  assert.equal(
    result.source,
    '<button class="btn" unsupported="value"><%= render Primer::Beta::Button.new(scheme: :primary) do %>Save<% end %></button>',
  )
})

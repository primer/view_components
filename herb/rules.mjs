import {existsSync, readFileSync} from 'node:fs'
import {join} from 'node:path'
import {getAttribute, getAttributeValue, getTagLocalName, Location} from '@herb-tools/core'
import {BaseRuleVisitor, ParserRule, SourceRule} from '@herb-tools/linter'
import {parse} from 'yaml'

const componentClasses = JSON.parse(readFileSync(new URL('../static/classes.json', import.meta.url), 'utf8'))
const deprecations = parse(
  readFileSync(new URL('../lib/primer/deprecations.yml', import.meta.url), 'utf8'),
).deprecations

function locationFor(source, start, end) {
  const startPrefix = source.slice(0, start)
  const endPrefix = source.slice(0, end)
  const startLine = startPrefix.split('\n').length
  const endLine = endPrefix.split('\n').length
  const startColumn = start - startPrefix.lastIndexOf('\n')
  const endColumn = end - endPrefix.lastIndexOf('\n')

  return Location.from(startLine, startColumn, endLine, endColumn)
}

function erbTags(source) {
  return [...source.matchAll(/<%[=#-]?[\s\S]*?%>/g)].map(match => ({
    source: match[0],
    start: match.index,
    end: match.index + match[0].length,
  }))
}

function htmlTags(source) {
  return [...source.matchAll(/<([a-z][\w:-]*)\b((?:[^<>]|<%[\s\S]*?%>)*)>/gi)].map(match => ({
    name: match[1].toLowerCase(),
    attributes: match[2],
    source: match[0],
    start: match.index,
    end: match.index + match[0].length,
  }))
}

function classNames(attributes = '') {
  const match = attributes.match(/(?:^|\s)class\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i)
  return (match?.[1] ?? match?.[2] ?? match?.[3] ?? '').split(/\s+/).filter(Boolean)
}

function classNamesForNode(node) {
  const attribute = getAttribute(node, 'class')
  if (!attribute?.value) return []

  return (getAttributeValue(attribute) ?? '').split(/\s+/).filter(Boolean)
}

function htmlRule(ruleName, predicate, message) {
  return class extends ParserRule {
    static ruleName = ruleName

    check(result, context) {
      const visitor = new (class extends BaseRuleVisitor {
        visitHTMLOpenTagNode(node) {
          if (predicate(node)) this.addOffense(message, node.location)
          super.visitHTMLOpenTagNode(node)
        }
      })(this.ruleName, context)

      visitor.visit(result.value)
      return visitor.offenses
    }
  }
}

function htmlAndErbRule(ruleName, htmlPredicate, erbPredicate, message) {
  return class extends ParserRule {
    static ruleName = ruleName

    check(result, context) {
      const visitor = new (class extends BaseRuleVisitor {
        visitHTMLOpenTagNode(node) {
          if (htmlPredicate(node)) this.addOffense(message, node.location)
          super.visitHTMLOpenTagNode(node)
        }

        visitERBContentNode(node) {
          if (erbPredicate(node.content?.value ?? '')) this.addOffense(message, node.location)
          super.visitERBContentNode(node)
        }
      })(this.ruleName, context)

      visitor.visit(result.value)
      return visitor.offenses
    }
  }
}

function sourceRule(ruleName, findOffenses, autocorrectable = false) {
  return class extends SourceRule {
    static ruleName = ruleName
    static autocorrectable = autocorrectable

    check(source, context) {
      return findOffenses(source, context).map(({start, end, message, replacement}) =>
        this.createOffense(
          message,
          locationFor(source, start, end),
          replacement === undefined || replacement === null
            ? undefined
            : {
                node: null,
                start,
                end,
                replacement,
              },
        ),
      )
    }

    autofix(offense, source) {
      const fix = offense.autofixContext
      if (!fix) return null

      return source.slice(0, fix.start) + fix.replacement + source.slice(fix.end)
    }
  }
}

function getDeprecations(context) {
  const projectPath = context?.projectPath ?? process.cwd()
  const customFile = join(projectPath, '.herb/primer-deprecations.yml')
  if (!existsSync(customFile)) return deprecations

  const customEntries = parse(readFileSync(customFile, 'utf8'))?.deprecations
  if (!Array.isArray(customEntries)) {
    throw new TypeError(`${customFile} must contain a deprecations array`)
  }

  for (const entry of customEntries) {
    if (
      typeof entry?.component !== 'string' ||
      (entry.autocorrect !== undefined && typeof entry.autocorrect !== 'boolean') ||
      (entry.replacement !== undefined && typeof entry.replacement !== 'string') ||
      (entry.guide !== undefined && typeof entry.guide !== 'string')
    ) {
      throw new TypeError(`${customFile} contains an invalid deprecation entry`)
    }
  }

  return [...new Map([...deprecations, ...customEntries].map(entry => [entry.component, entry])).values()]
}

function matchErb(source, predicate, message, replacementForTag) {
  return erbTags(source)
    .filter(tag => predicate(tag.source))
    .map(tag => ({
      start: tag.start,
      end: tag.end,
      message,
      replacement: replacementForTag?.(tag.source),
    }))
}

function erbInterpolation(value) {
  const blocks = [...value.matchAll(/<%=(.*?)%>/gs)]
  if (blocks.length === 0) return JSON.stringify(value)
  if (blocks.length === 1 && value.trim() === blocks[0][0]) return blocks[0][1].trim()

  let result = ''
  let offset = 0
  for (const block of blocks) {
    result += `${JSON.stringify(value.slice(offset, block.index)).slice(1, -1)}#{ ${block[1].trim()} }`
    offset = block.index + block[0].length
  }
  result += JSON.stringify(value.slice(offset)).slice(1, -1)
  return `"${result}"`
}

function parseAttributes(tag) {
  const attributes = []
  const source = tag.attributes
  const pattern = /([^\s=/>]+)(?:\s*=\s*(?:"((?:<%[\s\S]*?%>|[^"])*)"|'((?:<%[\s\S]*?%>|[^'])*)'|([^\s>]+)))?/g
  let match

  while ((match = pattern.exec(source))) {
    const name = match[1]
    if (name.startsWith('<%')) continue
    attributes.push({
      name,
      value: match[2] ?? match[3] ?? match[4],
      boolean: match[2] === undefined && match[3] === undefined && match[4] === undefined,
    })
  }

  return attributes
}

function systemArgument(name, value) {
  const key = name.startsWith('aria-') || name.startsWith('data-') ? JSON.stringify(name) : name
  return `${key}: ${value}`
}

function componentArguments(tag, kind) {
  const attributes = parseAttributes(tag)
  const classAttribute = attributes.find(attribute => attribute.name === 'class')
  if (classAttribute?.value?.includes('<%')) return null
  const erbBlocks = tag.source.match(/<%[\s\S]*?%>/g) ?? []
  if (
    erbBlocks.some(
      block => !/<%=\s*test_selector\(/.test(block) && !attributes.some(attribute => attribute.value?.includes(block)),
    )
  ) {
    return null
  }

  const argumentsList = []
  const defaultTag = kind === 'label' ? 'span' : kind === 'button' ? 'button' : tag.name
  if (tag.name !== defaultTag) argumentsList.push(`tag: :${tag.name}`)

  const classes = classAttribute?.value?.split(/\s+/).filter(Boolean) ?? []
  const classArguments = []
  const remainingClasses = []
  const handled = new Set()
  const mappedClasses = new Set()
  const mapClass = (name, key, value) => {
    if (classes.includes(name) && !handled.has(key)) {
      classArguments.push(`${key}: ${value}`)
      handled.add(key)
      mappedClasses.add(name)
      return true
    }
    return false
  }

  if (kind === 'button') {
    for (const className of classes) {
      if (className === 'btn-link' && mapClass(className, 'scheme', ':link')) continue
      if (className === 'btn-primary' && mapClass(className, 'scheme', ':primary')) continue
      if (className === 'btn-danger' && mapClass(className, 'scheme', ':danger')) continue
      if (className === 'btn-outline' && mapClass(className, 'scheme', ':outline')) continue
      if (className === 'btn-invisible' && mapClass(className, 'scheme', ':invisible')) continue
      if (className === 'btn-sm' && mapClass(className, 'size', ':small')) continue
      if (className === 'btn-block' && mapClass(className, 'block', 'true')) continue
      if (className === 'BtnGroup-item' && mapClass(className, 'group_item', 'true')) continue
    }
  } else if (kind === 'label') {
    for (const className of classes) {
      if (
        [
          'primary',
          'secondary',
          'accent',
          'success',
          'attention',
          'danger',
          'severe',
          'done',
          'sponsors',
          'info',
          'warning',
          'orange',
          'purple',
        ]
          .map(name => `Label--${name}`)
          .includes(className)
      ) {
        mapClass(className, 'scheme', `:${className.slice('Label--'.length)}`)
      } else if (className === 'Label--large') {
        mapClass(className, 'size', ':large')
      } else if (className === 'Label--inline') {
        mapClass(className, 'inline', 'true')
      }
    }
  } else if (kind === 'flash') {
    for (const className of classes) {
      const scheme = {'flash-success': ':success', 'flash-warn': ':warning', 'flash-error': ':danger'}[className]
      if (scheme) mapClass(className, 'scheme', scheme)
      else if (className === 'flash-full') mapClass(className, 'full', 'true')
    }
  }

  for (const className of classes) {
    if (className === 'btn' || className === 'Label' || className === 'flash' || className === 'close-button') continue
    if (mappedClasses.has(className)) continue

    const utility = className.match(/^([mp][trblxy]?)-(\d+)$/)
    if (utility) {
      classArguments.push(`${utility[1]}: ${utility[2]}`)
    } else {
      remainingClasses.push(className)
    }
  }
  if (remainingClasses.length) classArguments.push(`classes: ${JSON.stringify(remainingClasses.join(' '))}`)

  const allowedAttributes = {
    button: new Set(['disabled', 'type', 'href', 'name', 'value', 'tabindex']),
    label: new Set(['title']),
    flash: new Set(),
    clipboard: new Set(['role', 'tabindex', 'for', 'value', 'id', 'style']),
    include: new Set(['loading', 'src', 'accept', 'role', 'preload', 'tabindex', 'autofocus', 'hidden']),
    close: new Set(['type']),
  }[kind]

  for (const attribute of attributes) {
    const {name, value, boolean} = attribute
    if (name === 'class') {
      argumentsList.push(...classArguments)
      continue
    }
    if (allowedAttributes.has(name)) {
      if (boolean) {
        if (name !== 'disabled' && name !== 'autofocus' && name !== 'hidden') return null
        argumentsList.push(`${name}: true`)
      } else {
        if (name === 'type' && ['button', 'close'].includes(kind)) {
          if (!['button', 'submit', 'reset'].includes(value)) return null
          if (value === 'button') continue
          argumentsList.push(`type: :${value}`)
        } else {
          argumentsList.push(`${name}: ${erbInterpolation(value)}`)
        }
      }
    } else if (name === 'data-test-selector' && value !== undefined) {
      argumentsList.push(`test_selector: ${erbInterpolation(value)}`)
    } else if (name.startsWith('aria-') || name.startsWith('data-')) {
      if (boolean || value === undefined) return null
      argumentsList.push(systemArgument(name, erbInterpolation(value)))
    } else {
      return null
    }
  }

  const selector = tag.source.match(/<%=\s*test_selector\((.*?)\)\s*%>/)
  if (selector) argumentsList.push(`test_selector: ${selector[1].replaceAll("'", '"')}`)

  return argumentsList.join(', ')
}

function closingElement(source, tag) {
  const pattern = new RegExp(`<\\/?${tag.name}\\b[^>]*>`, 'gi')
  pattern.lastIndex = tag.end
  let depth = 1
  let match

  while ((match = pattern.exec(source))) {
    if (match[0].startsWith('</')) {
      depth -= 1
      if (depth === 0) return {start: match.index, end: pattern.lastIndex}
    } else if (!match[0].endsWith('/>')) {
      depth += 1
    }
  }

  return null
}

function componentMigrationRule(ruleName, component, message, kind, matches, block = true) {
  return sourceRule(
    ruleName,
    source => {
      const candidates = htmlTags(source)
        .filter(matches)
        .map(tag => ({tag, closing: closingElement(source, tag)}))

      const childrenOf = candidate =>
        candidates.filter(child => {
          if (!candidate.closing || !child.closing) return false
          if (child.tag.start <= candidate.tag.start || child.closing.end > candidate.closing.end) return false
          return !candidates.some(
            parent =>
              parent !== candidate &&
              parent.tag.start > candidate.tag.start &&
              parent.tag.start < child.tag.start &&
              parent.closing?.end >= child.closing.end &&
              parent.closing.end < candidate.closing.end,
          )
        })

      const build = candidate => {
        const {tag, closing} = candidate
        if (!closing) {
          return {
            replacement: null,
            ownFinding: {start: tag.start, end: tag.end, message},
            descendantFindings: [],
          }
        }

        const originalInner = source.slice(tag.end, closing.start)
        const children = childrenOf(candidate)
          .sort((a, b) => b.tag.start - a.tag.start)
          .map(child => ({child, result: build(child)}))
        let inner = originalInner

        for (const {child, result} of children) {
          if (result.replacement) {
            const start = child.tag.start - tag.end
            const end = child.closing.end - tag.end
            inner = inner.slice(0, start) + result.replacement + inner.slice(end)
          }
        }

        let args = componentArguments(tag, kind)
        if (kind === 'flash' && /[<>]/.test(inner)) args = null

        if (kind === 'close') {
          const icon = inner.trim()
          const iconCall = icon.match(
            /^<%=\s*(?:(?:primer_octicon|octicon)\(\s*:x(?:\s*,\s*(?:"aria-label"\s*:\s*["'][^"']*["']|aria:\s*\{\s*label:\s*["'][^"']*["']\s*\}))?\s*\)|render\s+Primer::Beta::Octicon(?:\.new)?\(\s*(?:icon:\s*)?:x(?:\s*,\s*aria:\s*\{\s*label:\s*["'][^"']*["']\s*\})?\s*\))\s*%>$/,
          )
          const tagLabel = parseAttributes(tag).find(attribute => attribute.name === 'aria-label')?.value
          const iconLabel = icon
            .match(/(?:"aria-label"\s*:\s*("[^"]*"|'[^']*')|label:\s*("[^"]*"|'[^']*'))/)
            ?.slice(1)
            .find(Boolean)
          if (!iconCall || (!tagLabel && !iconLabel)) args = null
          else if (!tagLabel) args = [args, `"aria-label": ${iconLabel}`].filter(Boolean).join(', ')
        }

        const replacement =
          args === null
            ? null
            : block
              ? (() => {
                  const content = inner.replace(/[ \t]*$/, '')
                  return `<%= render ${component}.new${args ? `(${args})` : ''} do %>${content}${inner.slice(content.length)}<% end %>`
                })()
              : `<%= render ${component}.new${args ? `(${args})` : ''} %>`

        const suggestion = replacement ? `\nTry using:\n\n${replacement}` : ''
        return {
          replacement,
          ownFinding: {
            start: tag.start,
            end: closing.end,
            message: `${message}${suggestion}`,
            replacement,
          },
          descendantFindings: children.flatMap(({result}) =>
            replacement && result.replacement
              ? result.descendantFindings
              : [result.ownFinding, ...result.descendantFindings],
          ),
        }
      }

      const roots = candidates.filter(
        candidate =>
          !candidates.some(
            parent =>
              parent !== candidate &&
              parent.closing &&
              candidate.closing &&
              parent.tag.start < candidate.tag.start &&
              parent.closing.end >= candidate.closing.end,
          ),
      )

      return roots.flatMap(candidate => {
        const result = build(candidate)
        return [result.ownFinding, ...result.descendantFindings]
      })
    },
    true,
  )
}

function deprecationMessage(deprecation) {
  const component = deprecation.component
  const replacement = deprecation.replacement
  const guide = deprecation.guide
  const parts = [`'${component}' has been deprecated.`]

  if (replacement) {
    parts.push(`Please update your code to use '${replacement}'.`)
    if (deprecation.autocorrect) parts.push("Use Rubocop's auto-correct, or replace it yourself.")
    if (guide) parts.push(`See ${guide} for more information.`)
  } else {
    parts.push('Unfortunately, there is no direct replacement.')
    parts.push(`See ${guide} for more information and available options.`)
  }

  return parts.join(' ')
}

const rules = {
  DeprecatedComponentsCounter: sourceRule('primer-deprecated-components', (source, context) => {
    const findings = []
    const componentDeprecations = getDeprecations(context)
    for (const erb of erbTags(source)) {
      const ruby = erb.source.replace(/^<%[=#-]?/, '').replace(/%>$/, '')
      for (const deprecation of componentDeprecations) {
        if (ruby.includes(deprecation.component)) {
          findings.push({
            start: erb.start,
            end: erb.end,
            message: deprecationMessage(deprecation),
          })
        }
      }
    }
    return findings
  }),

  ButtonComponentMigrationCounter: componentMigrationRule(
    'primer-button-component-migration',
    'Primer::Beta::Button',
    'Replace legacy `.btn` markup with `Primer::Beta::Button`.',
    'button',
    tag =>
      ['button', 'a', 'input', 'summary'].includes(tag.name) &&
      classNames(tag.attributes).some(name => ['btn', 'btn-link'].includes(name)) &&
      !classNames(tag.attributes).includes('close-button'),
  ),

  FlashMigrationCounter: componentMigrationRule(
    'primer-flash-component-migration',
    'Primer::Alpha::Banner',
    'Replace legacy `.flash` markup with `Primer::Alpha::Banner`.',
    'flash',
    tag => tag.name === 'div' && classNames(tag.attributes).includes('flash'),
  ),

  LabelComponentMigrationCounter: componentMigrationRule(
    'primer-label-component-migration',
    'Primer::Beta::Label',
    'Replace legacy `.Label` markup with `Primer::Beta::Label`.',
    'label',
    tag => classNames(tag.attributes).includes('Label'),
  ),

  ClipboardCopyComponentMigrationCounter: componentMigrationRule(
    'primer-clipboard-copy-component-migration',
    'Primer::Beta::ClipboardCopy',
    'Replace `<clipboard-copy>` with `Primer::Beta::ClipboardCopy`.',
    'clipboard',
    tag =>
      tag.name === 'clipboard-copy' &&
      /\b(?:for|value)\s*=/.test(tag.attributes) &&
      /\baria-label\s*=/.test(tag.attributes),
  ),

  CloseButtonComponentMigrationCounter: componentMigrationRule(
    'primer-close-button-component-migration',
    'Primer::Beta::CloseButton',
    'Replace legacy `.close-button` markup with `Primer::Beta::CloseButton`.',
    'close',
    tag => tag.name === 'button' && classNames(tag.attributes).includes('close-button'),
    false,
  ),

  IncludeFragmentComponentMigrationCounter: componentMigrationRule(
    'primer-include-fragment-component-migration',
    'Primer::Alpha::IncludeFragment',
    'Replace `<include-fragment>` with `Primer::Alpha::IncludeFragment`.',
    'include',
    tag => tag.name === 'include-fragment',
  ),

  BlankslateComponentMigrationCounter: htmlRule(
    'primer-blankslate-component-migration',
    node => getTagLocalName(node) === 'div' && classNamesForNode(node).includes('blankslate'),
    'Replace legacy `.blankslate` markup with `Primer::Beta::Blankslate`.',
  ),

  BreadcrumbsComponentMigrationCounter: htmlRule(
    'primer-breadcrumbs-component-migration',
    node =>
      getTagLocalName(node) === 'li' &&
      classNamesForNode(node).some(name => ['breadcrumb-item', 'breadcrumb-item-selected'].includes(name)),
    'Replace legacy breadcrumb markup with `Primer::Beta::Breadcrumbs`.',
  ),

  SelectMenuMigrationCounter: htmlRule(
    'primer-select-menu-migration',
    node => classNamesForNode(node).some(name => /^SelectMenu(?:-|$)/.test(name)),
    'Use the `Primer::Alpha::SelectPanel` component instead of SelectMenu.',
  ),

  SubheadComponentMigrationCounter: htmlRule(
    'primer-subhead-component-migration',
    node => getTagLocalName(node) === 'div' && classNamesForNode(node).includes('Subhead'),
    'Replace legacy `.Subhead` markup with `Primer::Beta::Subhead`.',
  ),

  TooltippedMigration: htmlAndErbRule(
    'primer-tooltipped-migration',
    node => classNamesForNode(node).includes('tooltipped'),
    ruby => /\b(?:classes|class)\s*:.*\btooltipped\b/.test(ruby),
    '`.tooltipped` is deprecated due to accessibility concerns. Use a Primer Tooltip component or remove the tooltip.',
  ),

  DetailsMenuMigration: htmlAndErbRule(
    'primer-details-menu-migration',
    node => getTagLocalName(node) === 'details-menu',
    ruby => /tag:?\s+:"details-menu"/.test(ruby),
    '`<details-menu>` is deprecated. Use `Primer::Alpha::ActionMenu`.',
  ),

  DisallowActionList: htmlRule(
    'primer-disallow-action-list',
    node => classNamesForNode(node).some(name => /ActionList[\w-]*/.test(name)),
    'ActionList classes are private to Primer View Components. Contact the #primer-rails Slack channel.',
  ),

  DisallowComponentCssCounter: htmlRule(
    'primer-disallow-component-css',
    node => classNamesForNode(node).some(name => Object.hasOwn(componentClasses, name)),
    'This CSS class is reserved for Primer View Components; use the corresponding component instead.',
  ),

  TwoColumnLayoutMigrationCounter: sourceRule('primer-two-column-layout-migration', source => {
    const findings = []
    for (const tag of htmlTags(source)) {
      if (tag.name !== 'div' || !classNames(tag.attributes).some(name => /^container-(?:xl|lg|md|sm)$/.test(name)))
        continue
      const remainder = source.slice(tag.end)
      const columns = [
        ...remainder.matchAll(
          /<div\b[^<>]*\bclass\s*=\s*["'][^"']*\bcol(?:-(?:xl|lg|md|sm))?-(\d{1,2})(?:-max)?[^"']*["'][^<>]*>/gi,
        ),
      ]
      if (columns.length >= 2 && columns.length <= 3) {
        findings.push({
          start: tag.start,
          end: tag.end,
          message: 'Consider using `Primer::Alpha::Layout` for this two-column layout.',
        })
      }
    }
    return findings
  }),

  SuperInComponentTemplates: sourceRule(
    'primer-super-in-component-templates',
    source =>
      matchErb(
        source,
        erb => /\bsuper\b/.test(erb),
        'Avoid calling `super` in component templates; call `render_parent` instead.',
        erb => erb.replace(/\bsuper\b/, 'render_parent'),
      ),
    true,
  ),

  MigrateDeprecatedFlashArguments: sourceRule('primer-deprecated-flash-arguments', source =>
    matchErb(
      source,
      erb => /Primer::Beta::Flash/.test(erb) && /\bspacious\s*:/.test(erb),
      'The `spacious` argument is deprecated. Use `mb: 4` instead.',
    ),
  ),

  BlankslateApiMigration: sourceRule('primer-blankslate-api-migration', source =>
    matchErb(
      source,
      erb => /Primer::BlankslateComponent/.test(erb),
      '`Primer::BlankslateComponent` is deprecated. Use `Primer::Beta::Blankslate`.',
    ),
  ),

  IconButtonComponent: sourceRule(
    'primer-icon-button-component-migration',
    source =>
      matchErb(
        source,
        erb => /Primer::IconButton/.test(erb),
        '`Primer::IconButton` is deprecated. Use `Primer::Beta::IconButton` instead.',
        erb => erb.replaceAll('Primer::IconButton', 'Primer::Beta::IconButton'),
      ),
    true,
  ),

  TruncateComponent: sourceRule('primer-truncate-component-migration', source =>
    matchErb(
      source,
      erb => /Primer::Truncate/.test(erb),
      '`Primer::Truncate` is deprecated. Use `Primer::Beta::Truncate` instead.',
    ),
  ),
}

export const customRules = Object.freeze(rules)
export const customRuleNames = Object.freeze(
  Object.values(rules)
    .map(Rule => Rule.ruleName)
    .sort(),
)

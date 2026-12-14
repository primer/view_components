import {existsSync, readFileSync} from 'node:fs'
import {join} from 'node:path'
import {
  CHARACTER_REFERENCE_PATTERN,
  HTML_NAMED_CHARACTER_REFERENCES,
  getAttribute,
  getAttributeValue,
  getTagLocalName,
  Location,
} from '@herb-tools/core'
import {BaseRuleVisitor, ParserRule, SourceRule} from '@herb-tools/linter'
import {ERBContentNode, HTMLCloseTagNode, HTMLElementNode, HTMLOpenTagNode, Herb} from '@herb-tools/node-wasm'
import {parse} from 'yaml'

await Herb.load()

const componentClasses = JSON.parse(readFileSync(new URL('../static/classes.json', import.meta.url), 'utf8'))
const deprecations = parse(
  readFileSync(new URL('../lib/primer/deprecations.yml', import.meta.url), 'utf8'),
).deprecations
const parsedDocuments = new Map()

function locationFor(source, start, end) {
  const startPrefix = source.slice(0, start)
  const endPrefix = source.slice(0, end)
  const startLine = startPrefix.split('\n').length
  const endLine = endPrefix.split('\n').length
  const startColumn = start - startPrefix.lastIndexOf('\n')
  const endColumn = end - endPrefix.lastIndexOf('\n')

  return Location.from(startLine, startColumn, endLine, endColumn)
}

function offsetForPosition(source, position) {
  let lineStart = 0
  for (let line = 1; line < position.line; line++) {
    lineStart = source.indexOf('\n', lineStart) + 1
  }

  const lineEnd = source.indexOf('\n', lineStart)
  const line = source.slice(lineStart, lineEnd === -1 ? source.length : lineEnd)
  return lineStart + Array.from(line).slice(0, position.column).join('').length
}

function parsedDocument(source) {
  if (!parsedDocuments.has(source)) {
    if (parsedDocuments.size >= 32) parsedDocuments.delete(parsedDocuments.keys().next().value)
    parsedDocuments.set(source, Herb.parse(source))
  }

  return parsedDocuments.get(source).value
}

function visitNodes(node, callback) {
  if (!node) return
  callback(node)
  for (const child of node.childNodes?.() ?? []) visitNodes(child, callback)
}

function erbTags(source) {
  const tags = []
  visitNodes(parsedDocument(source), node => {
    if (!(node instanceof ERBContentNode)) return

    const start = offsetForPosition(source, node.location.start)
    const end = offsetForPosition(source, node.location.end)
    const rubyStart = node.tag_opening ? offsetForPosition(source, node.tag_opening.location.end) : start
    const rubyEnd = node.tag_closing ? offsetForPosition(source, node.tag_closing.location.start) : end
    tags.push({
      source: source.slice(start, end),
      content: node.content?.value ?? '',
      start,
      end,
      rubyStart,
      rubyEnd,
    })
  })

  return tags
}

function htmlTags(source) {
  const tags = []
  visitNodes(parsedDocument(source), node => {
    if (!(node instanceof HTMLElementNode) || !(node.open_tag instanceof HTMLOpenTagNode)) return

    const start = offsetForPosition(source, node.open_tag.location.start)
    const end = offsetForPosition(source, node.open_tag.location.end)
    const nameEnd = offsetForPosition(source, node.open_tag.tag_name.location.end)
    const attributesEnd = source[end - 2] === '/' ? end - 2 : end - 1
    const close =
      node.close_tag instanceof HTMLCloseTagNode
        ? {
            start: offsetForPosition(source, node.close_tag.location.start),
            end: offsetForPosition(source, node.close_tag.location.end),
          }
        : null
    tags.push({
      name: node.tag_name.value.toLowerCase(),
      attributes: source.slice(nameEnd, attributesEnd),
      source: source.slice(start, end),
      start,
      end,
      close,
    })
  })

  return tags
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
  const customFile = join(projectPath, 'lib/primer/deprecations.yml')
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
    .filter(tag => predicate(erbRubySource(source, tag)))
    .map(tag => ({
      start: tag.start,
      end: tag.end,
      message,
      replacement: replacementForTag?.(tag.source),
    }))
}

function erbInterpolation(value) {
  const blocks = [...value.matchAll(/<%=(.*?)%>/gs)]
  if (/<%(?![=])/.test(value)) return null
  if (blocks.length === 0) return rubyString(value)
  if (blocks.length === 1 && value.trim() === blocks[0][0]) return blocks[0][1].trim()

  let result = ''
  let offset = 0
  for (const block of blocks) {
    result += `${escapeRubyString(decodeHtmlEntities(value.slice(offset, block.index)))}#{ ${block[1].trim()} }`
    offset = block.index + block[0].length
  }
  result += escapeRubyString(decodeHtmlEntities(value.slice(offset)))
  return `"${result}"`
}

function escapeRubyString(value) {
  return JSON.stringify(value)
    .slice(1, -1)
    .replace(/#(?=[{@$])/g, '\\#')
}

function rubyString(value) {
  return `"${escapeRubyString(decodeHtmlEntities(value))}"`
}

function decodeHtmlEntities(value) {
  return value.replace(CHARACTER_REFERENCE_PATTERN, (reference, hex, decimal, name) => {
    if (hex || decimal) {
      const codePoint = Number.parseInt(hex ?? decimal, hex ? 16 : 10)
      if (
        !Number.isInteger(codePoint) ||
        codePoint === 0 ||
        codePoint > 0x10ffff ||
        (codePoint >= 0xd800 && codePoint <= 0xdfff)
      ) {
        return '\uFFFD'
      }

      return String.fromCodePoint(codePoint)
    }

    return HTML_NAMED_CHARACTER_REFERENCES[name]?.characters ?? reference
  })
}

function rubyOffset(source, byteOffset) {
  return new TextDecoder().decode(new TextEncoder().encode(source).subarray(0, byteOffset)).length
}

function rubyNodes(source, callback) {
  const parsed = Herb.parseRuby(source)
  if (parsed.errors?.length) return false
  visitNodes(parsed.value, callback)
  return true
}

function erbRubySource(source, erb) {
  return source.slice(erb.rubyStart, erb.rubyEnd)
}

function rubyLocation(source, erb, location) {
  const rubySource = erbRubySource(source, erb)
  const start = erb.rubyStart + rubyOffset(rubySource, location.startOffset)
  const end = erb.rubyStart + rubyOffset(rubySource, location.startOffset + location.length)
  return {start, end}
}

function constantPathName(node) {
  if (node?.constructor?.name === 'ConstantReadNode') return node.name
  if (node?.constructor?.name === 'ConstantPathNode') {
    const parent = constantPathName(node.parent)
    return parent ? `${parent}::${node.name}` : null
  }
  return null
}

function hasBoxArgument(call) {
  return (
    call.arguments_?.arguments_?.some(
      argument =>
        ['HashNode', 'KeywordHashNode'].includes(argument.constructor.name) &&
        argument.elements?.some(
          element =>
            element.constructor.name === 'AssocNode' &&
            element.key.constructor.name === 'SymbolNode' &&
            element.key.unescaped?.value === 'box',
        ),
    ) ?? false
  )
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
  if (kind === 'label' && !['span', 'summary', 'a', 'div'].includes(tag.name)) return null
  if (tag.name !== defaultTag) argumentsList.push(`tag: :${tag.name}`)

  const classes = classAttribute?.value?.split(/\s+/).filter(Boolean) ?? []
  const classArguments = []
  const remainingClasses = []
  const handled = new Set()
  const mappedClasses = new Set()
  const consumedClasses = {
    button: new Set(['btn']),
    label: new Set(['Label']),
    flash: new Set(['flash']),
    close: new Set(['close-button']),
    clipboard: new Set(),
    include: new Set(),
  }[kind]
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
    if (consumedClasses.has(className)) continue
    if (mappedClasses.has(className)) continue

    const utility = className.match(/^([mp][trblxy]?)-(\d+)$/)
    if (utility) {
      classArguments.push(`${utility[1]}: ${utility[2]}`)
    } else {
      remainingClasses.push(className)
    }
  }
  if (remainingClasses.length) classArguments.push(`classes: ${rubyString(remainingClasses.join(' '))}`)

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
          const argumentValue = erbInterpolation(value)
          if (argumentValue === null) return null
          argumentsList.push(`${name}: ${argumentValue}`)
        }
      }
    } else if (name === 'data-test-selector' && value !== undefined) {
      const argumentValue = erbInterpolation(value)
      if (argumentValue === null) return null
      argumentsList.push(`test_selector: ${argumentValue}`)
    } else if (name.startsWith('aria-') || name.startsWith('data-')) {
      if (boolean || value === undefined) return null
      const argumentValue = erbInterpolation(value)
      if (argumentValue === null) return null
      argumentsList.push(systemArgument(name, argumentValue))
    } else {
      return null
    }
  }

  const selector = tag.source.match(/<%=\s*test_selector\((.*?)\)\s*%>/)
  if (selector) argumentsList.push(`test_selector: ${selector[1].replaceAll("'", '"')}`)

  return argumentsList.join(', ')
}

function closingElement(source, tag) {
  return tag.close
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
        if (kind === 'clipboard') {
          const names = new Set(parseAttributes(tag).map(attribute => attribute.name))
          if ((!names.has('for') && !names.has('value')) || !names.has('aria-label')) args = null
        }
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
          else if (!tagLabel && args !== null) args = [args, `"aria-label": ${iconLabel}`].filter(Boolean).join(', ')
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
      const ruby = erbRubySource(source, erb)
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
    tag => tag.name === 'clipboard-copy',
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
    const tags = htmlTags(source)
    const tagForElement = element => {
      if (!(element.open_tag instanceof HTMLOpenTagNode)) return null
      const start = offsetForPosition(source, element.open_tag.location.start)
      return tags.find(tag => tag.start === start)
    }
    const columnWidths = element => {
      if (!(element.open_tag instanceof HTMLOpenTagNode)) return null
      if (getTagLocalName(element.open_tag) !== 'div') return null

      const widths = new Map()
      for (const className of classNames(tagForElement(element)?.attributes)) {
        const match = className.match(/^col(?:-(xl|lg|md|sm))?-(\d{1,2})(?:-max)?$/)
        if (match) widths.set(match[1] ?? 'all', Number(match[2]))
      }

      const breakpoint = ['all', 'sm', 'md', 'lg', 'xl'].find(name => widths.has(name))
      return breakpoint ? widths.get(breakpoint) : null
    }

    visitNodes(parsedDocument(source), element => {
      if (!(element instanceof HTMLElementNode) || !(element.open_tag instanceof HTMLOpenTagNode)) return
      if (getTagLocalName(element.open_tag) !== 'div') return

      const tag = tagForElement(element)
      if (!tag || !classNames(tag.attributes).some(name => /^container-(?:xl|lg|md|sm)$/.test(name))) return

      let children = element.body.filter(child => child instanceof HTMLElementNode)
      if (
        children.length === 1 &&
        children[0].open_tag instanceof HTMLOpenTagNode &&
        classNames(tagForElement(children[0])?.attributes).includes('d-flex')
      ) {
        children = children[0].body.filter(child => child instanceof HTMLElementNode)
      }

      const columns = children.map(columnWidths)
      if (columns.length !== 2 || columns.some(width => width === null || width === undefined)) return

      const [sidebar, main] = [...columns].sort((a, b) => a - b)
      if (sidebar < 2 || sidebar > 4 || main < 8 || main > 10) return

      findings.push({
        start: tag.start,
        end: tag.end,
        message: 'Consider using `Primer::Alpha::Layout` for this two-column layout.',
      })
    })
    return findings
  }),

  SuperInComponentTemplates: sourceRule(
    'primer-super-in-component-templates',
    source => {
      const findings = []
      for (const erb of erbTags(source)) {
        const ruby = erbRubySource(source, erb)
        rubyNodes(ruby, node => {
          if (node.constructor.name !== 'ForwardingSuperNode') return
          const range = rubyLocation(source, erb, node.keywordLoc)
          findings.push({
            ...range,
            message: 'Avoid calling `super` in component templates; call `render_parent` instead.',
            replacement: 'render_parent',
          })
        })
      }
      return findings
    },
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
    source => {
      const findings = []
      for (const erb of erbTags(source)) {
        const ruby = erbRubySource(source, erb)
        rubyNodes(ruby, node => {
          if (
            node.constructor.name !== 'CallNode' ||
            node.name !== 'new' ||
            constantPathName(node.receiver) !== 'Primer::IconButton'
          ) {
            return
          }

          const range = rubyLocation(source, erb, node.receiver.location)
          findings.push({
            ...range,
            message: '`Primer::IconButton` is deprecated. Use `Primer::Beta::IconButton` instead.',
            replacement: hasBoxArgument(node) ? null : 'Primer::Beta::IconButton',
          })
        })
      }
      return findings
    },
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

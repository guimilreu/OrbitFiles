// Runs in a world apart from the text. The app calls the functions below by name.

const make = (tag, className, text) => {
  const node = document.createElement(tag)
  if (className) node.className = className
  if (text) node.textContent = text
  return node
}

const article = make('article')
const edge = make('aside', 'edge')
const canvas = make('canvas')
const label = make('output')
const contents = make('aside', 'contents')
edge.hidden = true
edge.append(canvas, label)
document.body.append(article, edge, contents)

let headings = []

let sources = []

// Only the blocks that changed are made again, so images don't blink while someone types.
function render(html, anchor, follows, isPicture) {
  if (article.className) stage('')
  document.body.classList.toggle('picture', isPicture)
  const fresh = make('template')
  fresh.innerHTML = html || '<p class="empty">Nothing here yet</p>'
  const count = fresh.content.textContent.match(/[\p{L}\p{N}]+(?:['’-][\p{L}\p{N}]+)*/gu)?.length ?? 0
  const length = isPicture ? '' : `${plural(count, 'word')}, ${Math.max(1, Math.round(count / 220))} min read`
  const nodes = [...fresh.content.childNodes]
  const next = nodes.map((node) => node.outerHTML ?? node.data ?? '')
  let start = 0
  while (start < next.length && next[start] === sources[start]) start++
  let end = 0
  while (end < Math.min(next.length, sources.length) - start && next.at(-1 - end) === sources.at(-1 - end)) end++
  const old = [...article.childNodes].slice(start, sources.length - end)
  const after = article.childNodes[sources.length - end] ?? null
  old.forEach((node) => node.remove())
  const scope = make('section')
  scope.append(...nodes.slice(start, next.length - end))
  dressTasks(scope)
  dressAlerts(scope)
  dressTables(scope)
  dressImages(scope)
  dressCode(scope)
  const changed = [...scope.childNodes]
  changed.forEach((node) => article.insertBefore(node, after))
  sources = next
  nameHeadings()
  listContents(length)
  measure()
  find(query)
  if (anchor) jump(anchor)
  else if (follows) reveal(changed.findLast((node) => node.nodeType === Node.ELEMENT_NODE))
}

const plural = (count, name) => `${count.toLocaleString('en-US')} ${name}${count === 1 ? '' : 's'}`

// Leaves the page empty for another way of showing a file.
function stage(name) {
  article.className = name
  article.replaceChildren()
  article.style = ''
  sources = []
  headings = []
  tree = null
  grid = null
  document.querySelector('.sheets')?.remove()
  document.querySelector('.peek')?.remove()
}

function scalePicture(scale) {
  const image = article.querySelector('img')
  if (!image) return
  image.style.width = scale === 1 ? '' : `${Math.min(image.naturalWidth || Infinity, innerWidth - 90, ((innerHeight - 60) * image.naturalWidth) / (image.naturalHeight || 1)) * scale}px`
  image.style.maxWidth = image.style.maxHeight = scale === 1 ? '' : 'none'
}

function reveal(node) {
  const box = node?.getBoundingClientRect()
  if (box && (box.bottom < 40 || box.bottom > innerHeight - 20)) scrollTo({ top: scrollY + box.bottom - innerHeight * 0.6 })
}

const readFraction = () => (reach > 0 ? scrollY / reach : 0)
const scrollToFraction = (fraction) => scrollTo({ top: fraction * reach, behavior: 'instant' })

function jump(anchor) {
  document.getElementById(anchor)?.scrollIntoView()
}

// Text

function dressTasks(scope) {
  for (const item of scope.querySelectorAll('li')) {
    const text = item.querySelector(':scope > p')?.firstChild
    const mark = text?.nodeType === Node.TEXT_NODE && text.data.match(/^\[([ xX])\]\s/)
    if (mark) {
      text.data = text.data.slice(mark[0].length)
      item.classList.add('task')
      item.classList.toggle('done', mark[1] !== ' ')
    }
  }
  for (const list of scope.querySelectorAll('ol')) {
    if ([...list.children].some((item) => item.value > 99)) list.classList.add('long')
  }
}

const alertIcons = {
  note: 'M12 11v7M12 6v.01',
  tip: 'M5 12.5l4.5 4.5L19 7.5',
  important: 'M12 5v14M6 8.5l12 7M18 8.5l-12 7',
  warning: 'M12 5v8M12 18v.01',
  caution: 'M6.5 6.5l11 11M17.5 6.5l-11 11',
}

function dressAlerts(scope) {
  for (const quote of scope.querySelectorAll('blockquote')) {
    const first = quote.querySelector(':scope > p')
    const text = first?.firstChild
    const mark = text?.nodeType === Node.TEXT_NODE && text.data.match(/^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*/i)
    if (!mark) continue
    const kind = mark[1].toLowerCase()
    text.data = text.data.slice(mark[0].length)
    if (!text.data && text.nextSibling?.nodeName === 'BR') text.nextSibling.remove()
    if (!first.textContent.trim() && !first.querySelector('img')) first.remove()
    const box = make('div', `alert ${kind}`)
    const icon = make('i')
    icon.innerHTML = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${alertIcons[kind]}"/></svg>`
    const body = make('div', 'body')
    body.append(make('b', '', mark[1][0].toUpperCase() + kind.slice(1)), ...quote.childNodes)
    box.append(icon, body)
    quote.replaceWith(box)
  }
}

function dressTables(scope) {
  for (const table of scope.querySelectorAll('table')) {
    const frame = make('div', 'table')
    table.replaceWith(frame)
    frame.append(table)
    // An empty header is a common trick for making a grid.
    const head = table.tHead
    if (head && !head.textContent.trim() && !head.querySelector('img')) head.remove()
  }
}

// An image alone in its paragraph is a figure. Badges and icons stay in the text.
function dressImages(scope) {
  for (const image of scope.querySelectorAll('p > img:only-child, p > a:only-child > img:only-child')) {
    const paragraph = image.closest('p')
    if (paragraph.textContent.trim() || paragraph.parentNode !== scope) continue
    const place = () => image.naturalWidth > 300 && paragraph.classList.add('figure')
    image.complete ? place() : image.addEventListener('load', place)
  }
}

// Code

const hash = 'python py ruby rb sh bash zsh shell console fish yaml yml toml ini conf dockerfile docker makefile make r perl elixir ex nix env'.split(' ')
const dash = 'sql lua haskell hs ada'.split(' ')
const tags = 'html xml svg vue svelte plist'.split(' ')
const plain = ['', 'text', 'txt', 'plain', 'plaintext', 'mermaid', 'markdown', 'md', 'log']
const keywords = new Set(
  `abstract actor and as assert async await begin bool boolean break case catch char chan class const constexpr continue crate
  declare def default defer del delete do done double echo elif else elsif end enum esac except export extends extension extern
  false fi final finally float fn for foreach from func function global go goto guard if impl implements import in include init
  inline inout instanceof int interface internal into is lambda let lock long loop macro match mod module mut mutating namespace
  new nil None nonisolated not null nullptr of open operator or override package pass private protected protocol pub public raise
  range readonly ref require rescue return select self Self short signed sizeof some static struct super sudo switch template then
  this throw throws trait true True False try type typedef typeof undefined union unless unsafe unsigned until use using val var
  virtual void where while with yield`.split(/\s+/),
)
const queries = new Set(
  `add all alter and as asc between by cascade case check column constraint create cross default delete desc distinct drop else end
  exists foreign from full group having if in index inner insert into is join key left like limit not null offset on or order outer
  primary references returning right select set table then union unique update using values view when where with`.split(/\s+/),
)

function dressCode(scope) {
  for (const block of scope.querySelectorAll('pre')) {
    const code = block.querySelector('code') ?? block
    const language = (block.dataset.language ?? '').toLowerCase()
    const source = code.textContent.replace(/\n$/, '')
    code.replaceChildren(...color(source, language))
    if (block.classList.contains('output')) continue
    const frame = make('div', 'code')
    frame.append(codeHeader(block.dataset.language, source), block.cloneNode())
    frame.lastChild.append(code)
    block.replaceWith(frame)
  }
}

function codeHeader(name, source) {
    const header = make('header')
    const button = make('button', '', 'Copy')
    button.onclick = () => {
      webkit.messageHandlers.copy.postMessage(source)
      button.textContent = 'Copied'
      button.classList.add('done')
      setTimeout(() => {
        button.textContent = 'Copy'
        button.classList.remove('done')
      }, 1400)
    }
    header.append(make('span', '', name), button)
    return header
}

function color(source, language) {
  if (plain.includes(language)) return [source]
  if (language === 'diff' || language === 'patch') {
    return source.split(/(?<=\n)/).map((line) => (/^[+-]/.test(line) ? make('span', line[0] === '+' ? 'add' : 'del', line) : line))
  }
  const strings = String.raw`"""[\s\S]*?"""|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|${'`'}(?:\\.|[^${'`'}\\])*${'`'}`
  const isTags = tags.includes(language)
  const comment = isTags
    ? String.raw`<!--[\s\S]*?-->`
    : hash.includes(language)
      ? String.raw`(?<![^\s])#.*`
      : dash.includes(language)
        ? String.raw`--.*|/\*[\s\S]*?\*/`
        : language === 'css'
          ? String.raw`/\*[\s\S]*?\*/`
          : String.raw`(?<!:)//.*|/\*[\s\S]*?\*/`
  const word = isTags ? String.raw`</?[\w:-]+|/?>|[\w:-]+(?==)` : String.raw`[@$]?[A-Za-z_][\w]*`
  const number = String.raw`#[\da-fA-F]{3,8}\b|\b\d[\w.]*`
  const pattern = new RegExp(`(?<c>${comment})|(?<s>${strings})|(?<n>${number})|(?<w>${word})`, 'g')
  const out = []
  let last = 0
  for (const found of source.matchAll(pattern)) {
    const text = found[0]
    const { c, s, n } = found.groups
    const rest = source.slice(found.index + text.length, found.index + text.length + 12)
    let kind = ''
    if (c) kind = 'c'
    else if (s) kind = /^\s*:/.test(rest) && ['json', 'jsonc', 'json5'].includes(language) ? 'f' : 's'
    else if (n) kind = 'n'
    else if (isTags) kind = /^[</>]/.test(text) ? 'k' : 'f'
    else if (language === 'sql' ? queries.has(text.toLowerCase()) : keywords.has(text)) kind = 'k'
    else if (/^\(/.test(rest) || (/^\s*:/.test(rest) && ['yaml', 'yml', 'css'].includes(language)) || (/^\s*=/.test(rest) && language === 'toml')) kind = 'f'
    else if (/^[@A-Z]/.test(text)) kind = 't'
    if (!kind) continue
    out.push(source.slice(last, found.index), make('span', kind, text))
    last = found.index + text.length
  }
  out.push(source.slice(last))
  return out
}

// A whole file of code

const prose = ['', 'txt', 'log', 'text']

function renderCode(text, language, warning) {
  const top = scrollY
  stage('source')
  const source = text.replace(/\r\n?/g, '\n').replace(/\n$/, '')
  const lines = source.split('\n').length
  const isProse = prose.includes(language)
  const frame = make('div', isProse ? 'code prose' : 'code')
  const body = make('div', 'lines')
  const code = make('pre')
  // Coloring a huge file would freeze the page.
  code.append(...(source.length < 400000 ? color(source, language) : [source]))
  if (!isProse) body.append(make('pre', 'gutter', Array.from({ length: lines }, (_, line) => line + 1).join('\n')))
  body.append(code)
  frame.append(codeHeader(language, text), body)
  if (warning) {
    article.append(make('blockquote'))
    article.firstChild.append(make('p', '', `[!CAUTION] ${warning}`))
    dressAlerts(article)
  }
  article.append(frame)
  listContents(plural(lines, 'line'))
  measure()
  find(query)
  scrollTo({ top, behavior: 'instant' })
}

// JSON as a tree. Numbers stay as they were written, so none is rounded.

let tree = null

function readJSON(source) {
  let at = 0
  const skip = () => {
    while (at < source.length && ' \t\n\r\ufeff'.includes(source[at])) at++
  }
  const fail = () => {
    const line = source.slice(0, at).split('\n').length
    throw new SyntaxError(at >= source.length ? 'The JSON ends before it should.' : `The JSON has a mistake on line ${line}.`)
  }
  const token = (pattern) => {
    pattern.lastIndex = at
    const match = pattern.exec(source)
    if (!match) fail()
    at = pattern.lastIndex
    return match[0]
  }
  const string = () => token(/"(?:[^"\\\u0000-\u001f]|\\(?:["\\/bfnrt]|u[\da-fA-F]{4}))*"/y)
  const value = () => {
    skip()
    const start = at
    const mark = source[at]
    if (mark === '{' || mark === '[') {
      const isObject = mark === '{'
      const close = isObject ? '}' : ']'
      const items = []
      at++
      skip()
      if (source[at] === close) at++
      else {
        while (true) {
          skip()
          let key = null
          if (isObject) {
            key = string()
            skip()
            if (source[at++] !== ':') {
              at--
              fail()
            }
          }
          items.push({ key, ...value() })
          skip()
          if (source[at] === close) {
            at++
            break
          }
          if (source[at] !== ',') fail()
          at++
        }
      }
      return { kind: isObject ? 'object' : 'array', items, start, end: at }
    }
    if (mark === '"') return { kind: 's', raw: string(), start, end: at }
    const raw = token(/-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?|true|false|null/y)
    return { kind: /^[tfn]/.test(raw) ? 'k' : 'n', raw, start, end: at }
  }
  const root = value()
  skip()
  if (at < source.length) fail()
  return root
}

function renderJSON(text) {
  let root
  try {
    root = readJSON(text)
  } catch (error) {
    // Too many levels for a tree is not a mistake in the file.
    return renderCode(text, 'json', error instanceof SyntaxError ? error.message : '')
  }
  const top = scrollY
  stage('source')
  const frame = make('div', 'code')
  const body = make('div', 'tree')
  tree = { text, low: text.toLowerCase(), root }
  body.append(branch(root, null, 0))
  frame.append(codeHeader('json', text), body)
  article.append(frame)
  listContents(root.items ? plural(root.items.length, root.kind === 'object' ? 'key' : 'item') : '1 value')
  measure()
  find(query)
  scrollTo({ top, behavior: 'instant' })
}

function branch(node, index, depth) {
  const name = node.key ?? index
  const label = name === null ? [] : [make('span', node.key ? 'f' : 'c', `${name}`), make('span', 'c', ': ')]
  if (!node.items) {
    const leaf = make('div', 'leaf')
    leaf.append(...label, make('span', node.kind, node.raw))
    return leaf
  }
  const box = make('details')
  const title = make('summary')
  const count = plural(node.items.length, node.kind === 'object' ? 'key' : 'item')
  title.append(...label, make('span', 'c', node.kind === 'object' ? `{ ${count} }` : `[ ${count} ]`))
  box.append(title)
  // Children are only made when they are seen.
  const fill = () => {
    if (box.children.length > 1) return
    const inside = make('div', 'inside')
    const more = (from) => {
      inside.querySelector(':scope > button')?.remove()
      const isList = node.kind === 'array'
      inside.append(...node.items.slice(from, from + 500).map((child, offset) => branch(child, isList ? from + offset : null, depth + 1)))
      if (from + 500 < node.items.length) {
        const button = make('button', '', `Show more of the ${count}`)
        button.onclick = () => more(from + 500)
        inside.append(button)
      }
    }
    more(0)
    box.append(inside)
  }
  node.open = () => {
    fill()
    box.open = true
  }
  box.addEventListener('toggle', () => box.open && fill())
  if (depth < 2 && node.items.length <= 100) node.open()
  return box
}

// Search only sees what is open, so it opens the way to each match.
function openMatches(node, text) {
  if (!node.items || !tree.low.slice(node.start, node.end).includes(text)) return
  node.open?.()
  node.items.slice(0, 500).forEach((child) => openMatches(child, text))
}

// Tables. Only the rows in sight exist, so size doesn't matter.

let grid = null
const mostColumns = 400

const letters = (index) => (index < 26 ? '' : letters(Math.floor(index / 26) - 1)) + String.fromCharCode(65 + (index % 26))
const isNumber = (text) => /^\s*[-+(]?\s*(?:[$€£¥]|R\$)?\s*[-+]?\d[\d.,]*(?:[eE][-+]?\d+)?\s*[%€)]?\s*$/.test(text)

// "1.234,56" and "1,234.56" are the same number.
function amount(text) {
  let bare = text.replace(/[^\d.,eE+-]/g, '')
  const comma = bare.lastIndexOf(',')
  const point = bare.lastIndexOf('.')
  if (comma > point && (point >= 0 || !/^[-+]?\d{1,3}(,\d{3})+$/.test(bare))) bare = bare.replace(/\./g, '').replace(',', '.')
  else bare = bare.replace(/,/g, '')
  return parseFloat(bare) * (/^\s*\(/.test(text) ? -1 : 1)
}

function renderGrid(sheets, isTable) {
  const old = grid
  const top = scrollY
  stage('grid')
  grid = { sheets: JSON.parse(sheets), isTable, sheet: 0, sort: null, at: null }
  if (old && old.sheets[old.sheet]?.name === grid.sheets[old.sheet]?.name) Object.assign(grid, { sheet: old.sheet, sort: old.sort })
  if (grid.sheets.length > 1) {
    const tabs = make('nav', 'sheets')
    grid.sheets.forEach((sheet, index) => {
      const button = make('button', '', sheet.name)
      button.onclick = () => {
        Object.assign(grid, { sheet: index, sort: null, at: null })
        scrollTo({ top: 0, left: 0, behavior: 'instant' })
        buildGrid()
      }
      tabs.append(button)
    })
    document.body.append(tabs)
  }
  buildGrid()
  scrollTo({ top: old ? top : 0, left: scrollX, behavior: 'instant' })
}

function buildGrid() {
  const { rows } = grid.sheets[grid.sheet]
  grid.rows = rows
  grid.first = grid.isTable ? 1 : 0
  const widest = rows.reduce((most, row) => Math.max(most, row.length), 0)
  grid.columns = Math.min(mostColumns, widest)
  grid.names = Array.from({ length: grid.columns }, (_, column) => (grid.isTable ? (rows[0][column] ?? '') : letters(column)))
  const sample = rows.slice(grid.first, 300)
  grid.numeric = grid.names.map((_, column) => {
    const filled = sample.map((row) => row[column]).filter((cell) => cell?.trim())
    return filled.length > 0 && filled.filter(isNumber).length > filled.length * 0.6
  })
  grid.widths = grid.names.map((name, column) => {
    const longest = sample.reduce((most, row) => Math.max(most, row[column]?.length ?? 0), 0)
    return Math.round(Math.min(380, Math.max(84, name.length * 9.6 + 56, longest * 8.6 + 38)))
  })
  document.querySelectorAll('.sheets button').forEach((button, index) => button.classList.toggle('on', index === grid.sheet))
  const total = rows.length - grid.first
  const length = `${plural(Math.max(0, total), 'row')}, ${plural(widest, 'column')}${widest > mostColumns ? `. Only the first ${mostColumns} are shown` : ''}`
  listContents(length)
  const nav = contents.querySelector('nav')
  grid.names.forEach((name, column) => {
    const link = make('a', '', name || letters(column))
    link.onclick = () => {
      scrollTo({ left: grid.widths.slice(0, column).reduce((sum, width) => sum + width, 0) })
      toggleContents(false)
    }
    nav.append(link)
  })
  orderGrid()
}

function orderGrid() {
  const text = query.toLowerCase()
  const { rows, sort } = grid
  let order = []
  for (let index = grid.first; index < rows.length; index++) {
    if (!text || rows[index].some((cell) => cell.toLowerCase().includes(text))) order.push(index)
  }
  if (sort) {
    const { column, way } = sort
    const words = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' })
    const cell = (index) => rows[index][column] ?? ''
    const compare = grid.numeric[column] ? (a, b) => (amount(cell(a)) || 0) - (amount(cell(b)) || 0) : (a, b) => words.compare(cell(a), cell(b))
    // Empty cells stay at the end both ways.
    order.sort((a, b) => (cell(a) === '') - (cell(b) === '') || compare(a, b) * way)
  }
  grid.order = order
  // Browsers have a limit for how tall a page can be.
  grid.tall = Math.min(42, 30000000 / Math.max(1, order.length))
  drawGrid()
  measure()
  return [order.length, Math.max(0, rows.length - grid.first)]
}

function drawGrid() {
  const head = make('div', 'head')
  head.append(make('span', 'num'))
  grid.names.forEach((name, column) => {
    const button = make('button', grid.numeric[column] ? 'right' : '', name)
    if (grid.sort?.column === column) button.append(make('i', '', grid.sort.way > 0 ? '↑' : '↓'))
    button.title = name
    button.onclick = () => {
      const { sort } = grid
      grid.sort = sort?.column !== column ? { column, way: 1 } : sort.way > 0 ? { column, way: -1 } : null
      grid.at = null
      orderGrid()
    }
    head.append(button)
  })
  const body = make('div', 'rows')
  body.style.height = `${grid.order.length * grid.tall}px`
  const digits = `${grid.rows.length}`.length
  article.style.setProperty('--columns', [`${digits * 9 + 30}px`, ...grid.widths.map((width) => `${width}px`)].join(' '))
  article.style.setProperty('--tall', `${grid.tall}px`)
  article.replaceChildren(head, body)
  if (!grid.order.length) body.append(make('p', 'empty', query ? 'No row has this text' : 'No rows yet'))
  if (grid.isTable && !query) {
    const add = make('button', 'add', 'Add row')
    add.onclick = () => webkit.messageHandlers.row.postMessage('')
    article.append(add)
  }
  grid.body = body
  grid.drawn = null
  drawRows()
}

function drawRows(all) {
  if (!grid?.body || !grid.order.length) return
  const seen = Math.max(0, scrollY - grid.body.offsetTop)
  const from = all ? 0 : Math.max(0, Math.floor(seen / grid.tall) - 12)
  const to = all ? grid.order.length : Math.min(grid.order.length, Math.ceil((seen + innerHeight) / grid.tall) + 12)
  // While a cell is being written, its row can't go away.
  if (grid.input || (grid.drawn && grid.drawn.from <= Math.max(0, from + 8) && grid.drawn.to >= Math.min(grid.order.length, to - 8))) return
  grid.drawn = { from, to }
  const text = query.toLowerCase()
  const rows = []
  for (let place = from; place < to; place++) {
    const index = grid.order[place]
    const row = make('div', 'row')
    row.style.translate = `0 ${place * grid.tall}px`
    row.append(make('span', 'num', `${index + 1}`))
    for (let column = 0; column < grid.columns; column++) {
      const value = grid.rows[index][column] ?? ''
      const cell = make('span', grid.numeric[column] ? 'right' : '', value.length > 300 ? value.slice(0, 300) : value)
      if (text && value.toLowerCase().includes(text)) cell.classList.add('found')
      cell.dataset.place = place
      cell.dataset.column = column
      row.append(cell)
    }
    rows.push(row)
  }
  grid.body.replaceChildren(...rows)
  showChosen()
}

const cellAt = ({ place, column }) => grid.body.querySelector(`[data-place="${place}"][data-column="${column}"]`)

function showChosen() {
  grid.body.querySelector('.chosen')?.classList.remove('chosen')
  document.querySelector('.peek')?.remove()
  if (!grid.at) return
  const cell = cellAt(grid.at)
  cell?.classList.add('chosen')
  const index = grid.order[grid.at.place]
  const value = grid.rows[index]?.[grid.at.column] ?? ''
  const formula = grid.sheets[grid.sheet].formulas?.[`${index},${grid.at.column}`]
  // What doesn't fit in the cell shows up whole at the bottom.
  if (formula || (cell && cell.scrollWidth > cell.clientWidth + 1) || value.length > 300 || value.includes('\n')) document.body.append(make('output', 'peek', formula ?? value))
}

function choose(place, column) {
  if (!grid.order.length) return
  grid.at = { place: Math.min(grid.order.length - 1, Math.max(0, place)), column: Math.min(grid.columns - 1, Math.max(0, column)) }
  const top = grid.body.offsetTop + grid.at.place * grid.tall
  if (top < scrollY + 60) scrollTo({ top: top - 60, behavior: 'instant' })
  if (top + grid.tall > scrollY + innerHeight - 70) scrollTo({ top: top + grid.tall - innerHeight + 70, behavior: 'instant' })
  drawRows()
  showChosen()
  const box = cellAt(grid.at)?.getBoundingClientRect()
  if (box && box.left < 70) scrollBy({ left: box.left - 80, behavior: 'instant' })
  if (box && box.right > innerWidth - 70) scrollBy({ left: box.right - innerWidth + 80, behavior: 'instant' })
}

function writeCell(start) {
  if (!grid.isTable || !grid.at || grid.input) return
  const { place, column } = grid.at
  const index = grid.order[place]
  const old = grid.rows[index][column] ?? ''
  const input = make('textarea')
  input.value = start ?? old
  grid.input = input
  cellAt(grid.at).replaceChildren(input)
  input.focus()
  input.select()
  if (start !== undefined) input.setSelectionRange(start.length, start.length)
  const finish = (keeps) => {
    if (grid?.input !== input) return
    grid.input = null
    if (keeps && input.value !== old) {
      while (grid.rows[index].length <= column) grid.rows[index].push('')
      grid.rows[index][column] = input.value
      webkit.messageHandlers.cell.postMessage({ row: index, column, value: input.value })
    }
    grid.drawn = null
    drawRows()
  }
  input.onblur = () => finish(true)
  input.onkeydown = (event) => {
    event.stopPropagation()
    const ways = { Enter: [1, 0], Tab: [0, event.shiftKey ? -1 : 1] }
    if (event.key === 'Escape') finish(false)
    else if (ways[event.key] && !(event.key === 'Enter' && event.altKey)) {
      event.preventDefault()
      finish(true)
      choose(place + ways[event.key][0], column + ways[event.key][1])
    }
  }
}

function setRow(index, cells) {
  if (!grid) return
  grid.rows[index] = cells
  grid.drawn = null
  drawRows()
}

function addRow(cells) {
  if (!grid) return
  grid.rows.push(cells)
  buildGrid()
  if (grid.columns) choose(grid.order.indexOf(grid.rows.length - 1), 0)
}

function removeRow() {
  if (!grid) return
  grid.rows.pop()
  grid.at = null
  buildGrid()
}

function drawForPrint(isStarting) {
  if (!grid) return false
  if (isStarting && grid.order.length > 20000) return false
  grid.drawn = null
  drawRows(isStarting)
  return true
}

article.addEventListener('mousedown', (event) => {
  const { place, column } = event.target.dataset
  if (grid && place) choose(+place, +column)
})
article.addEventListener('dblclick', (event) => grid && event.target.dataset.place && writeCell())
addEventListener('keydown', (event) => {
  if (!grid?.at || grid.input || event.ctrlKey) return
  const { place, column } = grid.at
  const page = Math.floor(innerHeight / grid.tall) - 3
  const moves = { ArrowUp: [-1, 0], ArrowDown: [1, 0], ArrowLeft: [0, -1], ArrowRight: [0, 1], Tab: [0, event.shiftKey ? -1 : 1], PageUp: [-page, 0], PageDown: [page, 0] }
  if (event.metaKey) {
    if (event.key !== 'c') return
    webkit.messageHandlers.copy.postMessage(grid.rows[grid.order[place]][column] ?? '')
  } else if (moves[event.key]) choose(place + moves[event.key][0], column + moves[event.key][1])
  else if (event.key === 'Enter') writeCell()
  else if (event.key === 'Escape') {
    grid.at = null
    showChosen()
  } else if ((event.key === 'Backspace' || event.key === 'Delete') && grid.isTable) {
    writeCell('')
    grid.input.blur()
  } else if (event.key.length === 1 && grid.isTable) writeCell(event.key)
  else return
  event.preventDefault()
})

// Headings

function nameHeadings() {
  headings = [...article.querySelectorAll('h1, h2, h3')].filter((heading) => heading.textContent.trim())
  const used = new Map()
  for (const heading of article.querySelectorAll('h1, h2, h3, h4, h5, h6')) {
    const slug = heading.textContent.trim().toLowerCase().replace(/[^\p{L}\p{N}\s_-]/gu, '').replace(/\s/g, '-')
    const count = used.get(slug) ?? 0
    used.set(slug, count + 1)
    // An id written in the file stays.
    if (heading.id && !heading.dataset.named) continue
    heading.dataset.named = 'yes'
    heading.id = count ? `${slug}-${count}` : slug
  }
}

function listContents(length) {
  const nav = make('nav')
  for (const heading of headings) {
    const link = make('a', heading.tagName === 'H3' ? 'sub' : '', heading.textContent)
    link.onclick = () => {
      heading.scrollIntoView()
      toggleContents(false)
    }
    nav.append(link)
  }
  contents.replaceChildren(make('h2', '', 'Contents'), make('p', '', length), nav)
}

function toggleContents(on = !contents.classList.contains('on')) {
  contents.classList.toggle('on', on)
  if (on) contents.querySelector('a.on')?.scrollIntoView({ block: 'nearest', behavior: 'instant' })
}

addEventListener('keydown', (event) => event.key === 'Escape' && toggleContents(false))
article.addEventListener('pointerdown', () => toggleContents(false))

// The edge: dots that heat up where the reading is

const pad = 22
const step = 13
const ramp = ['#be2864', '#f03e30', '#ff841c', '#ffd054', '#fff6d2']
const calm = matchMedia('(prefers-reduced-motion: reduce)')
let marks = []
let reach = 0
let height = 0
let at = 0
let finger = null
let frame = 0

const root = document.documentElement
const target = () => pad + (reach ? Math.min(1, Math.max(0, scrollY / reach)) : 0) * (height - pad * 2)

function measure() {
  reach = root.scrollHeight - innerHeight
  edge.hidden = reach < 40
  height = edge.clientHeight
  const scale = devicePixelRatio
  canvas.width = edge.clientWidth * scale
  canvas.height = height * scale
  canvas.getContext('2d').setTransform(scale, 0, 0, scale, 0, 0)
  marks = headings.map((heading) => {
    const top = heading.getBoundingClientRect().top + scrollY - 28
    return { heading, top, y: pad + Math.min(1, Math.max(0, top / reach)) * (height - pad * 2) }
  })
  wake()
}

function wake() {
  frame ||= requestAnimationFrame(tick)
}

function tick() {
  frame = 0
  drawRows()
  const goal = target()
  at = calm.matches || Math.abs(goal - at) < 0.3 ? goal : at + (goal - at) * 0.24
  draw()
  if (at !== goal) wake()
  if (grid) return
  const now = marks.findLast((mark) => mark.top <= scrollY + 60)
  contents.querySelectorAll('a').forEach((link, index) => link.classList.toggle('on', marks[index] === now))
}

function draw() {
  const pen = canvas.getContext('2d')
  const width = edge.clientWidth
  pen.clearRect(0, 0, width, height)
  const rows = Math.floor((height - pad * 2) / step)
  const gap = (height - pad * 2) / rows
  const near = (y, center, spread) => Math.exp(-((y - center) ** 2) / (2 * spread ** 2))
  const titled = new Set(marks.filter((mark) => mark.heading.tagName !== 'H3').map((mark) => Math.round((mark.y - pad) / gap)))
  for (let row = 0; row <= rows; row++) {
    const y = pad + row * gap
    const heat = Math.max(near(y, at, 24), finger === null ? 0 : near(y, finger, 16) * 0.7)
    if (titled.has(row) && heat < 0.5) {
      pen.fillStyle = y <= at ? '#ffab2e' : '#fff'
      pen.beginPath()
      pen.roundRect(width / 2 - 9, y - 2, 18, 4, 2)
      pen.fill()
      continue
    }
    for (const x of [width / 2 - 6.5, width / 2 + 6.5]) {
      pen.fillStyle = heat > 0.12 ? ramp[Math.min(4, Math.floor(heat * 5))] : y <= at ? '#ffab2e' : '#ffffff59'
      pen.beginPath()
      pen.arc(x, y, heat > 0.12 ? 2 + heat * 4 : y <= at ? 2 : 1.4, 0, 7)
      pen.fill()
    }
  }
}

const nearest = (y) => marks.reduce((best, mark) => (!best || Math.abs(mark.y - y) < Math.abs(best.y - y) ? mark : best), null)
const scrollToFinger = (behavior) => scrollTo({ top: ((finger - pad) / (height - pad * 2)) * reach, behavior })

edge.addEventListener('pointermove', (event) => {
  finger = event.clientY - edge.getBoundingClientRect().top
  const mark = nearest(finger)
  if (mark) {
    label.textContent = mark.heading.textContent
    label.style.translate = `0 ${Math.min(height - 44, Math.max(0, mark.y - 22))}px`
    label.classList.add('on')
  }
  if (event.buttons) scrollToFinger('instant')
  wake()
})
edge.addEventListener('pointerleave', () => {
  finger = null
  label.classList.remove('on')
  wake()
})
edge.addEventListener('pointerdown', (event) => {
  edge.setPointerCapture(event.pointerId)
  event.preventDefault()
  const mark = nearest(finger)
  if (mark && Math.abs(mark.y - finger) < 10) mark.heading.scrollIntoView()
  else scrollToFinger('smooth')
})

addEventListener('scroll', wake, { passive: true })
addEventListener('resize', measure)
new ResizeObserver(measure).observe(article)

// Search

let query = ''
let found = []
let chosen = 0

function find(text) {
  const isSame = text === query
  query = text
  if (grid) return isSame && grid.order ? [grid.order.length, grid.rows.length - grid.first] : orderGrid()
  if (tree && query) openMatches(tree.root, query.toLowerCase())
  found = []
  if (query) {
    // Joins the whole text, to also find what crosses bold, links or code colors.
    const walker = document.createTreeWalker(article, NodeFilter.SHOW_TEXT, (node) => (node.parentNode.closest('button, .gutter') ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT))
    const nodes = []
    let all = ''
    while (walker.nextNode()) {
      nodes.push({ node: walker.currentNode, start: all.length })
      all += walker.currentNode.data
    }
    let index = 0
    const place = (offset) => {
      while (index + 1 < nodes.length && nodes[index + 1].start <= offset) index++
      return [nodes[index].node, offset - nodes[index].start]
    }
    const pattern = new RegExp(query.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'giu')
    for (const match of all.matchAll(pattern)) {
      const range = new Range()
      range.setStart(...place(match.index))
      const [node, offset] = place(match.index + match[0].length - 1)
      range.setEnd(node, offset + 1)
      found.push(range)
    }
  }
  if (!isSame) chosen = Math.max(0, found.findIndex((range) => range.getBoundingClientRect().top >= 0))
  return mark(!isSame)
}

function findNext(offset) {
  if (grid) return [grid.order.length, grid.rows.length - grid.first]
  if (found.length) chosen = (chosen + offset + found.length) % found.length
  return mark(true)
}

function mark(scrolls) {
  chosen = Math.min(chosen, Math.max(0, found.length - 1))
  CSS.highlights.set('match', new Highlight(...found))
  const now = new Highlight(...found.slice(chosen, chosen + 1))
  now.priority = 1
  CSS.highlights.set('match-now', now)
  const box = found[chosen]?.getBoundingClientRect()
  if (scrolls && box && (box.top < 40 || box.bottom > innerHeight - 40)) scrollTo({ top: scrollY + box.top - innerHeight / 3 })
  return [found.length ? chosen + 1 : 0, found.length]
}

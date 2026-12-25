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
function render(html, length, anchor, follows) {
  const fresh = make('template')
  fresh.innerHTML = html || '<p class="empty">Nothing here yet</p>'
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
    const frame = make('div', 'code')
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
    header.append(make('span', '', block.dataset.language), button)
    block.replaceWith(frame)
    frame.append(header, block)
  }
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
  const goal = target()
  at = calm.matches || Math.abs(goal - at) < 0.3 ? goal : at + (goal - at) * 0.24
  draw()
  if (at !== goal) wake()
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
  found = []
  if (query) {
    // Joins the whole text, to also find what crosses bold, links or code colors.
    const walker = document.createTreeWalker(article, NodeFilter.SHOW_TEXT)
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

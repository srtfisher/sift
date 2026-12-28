#!/usr/bin/env node
// Writes site/changelog.html from CHANGELOG.md. Run it after changing CHANGELOG.md.
import { readFileSync, writeFileSync } from 'node:fs'

const root = new URL('../', import.meta.url)
const markdown = readFileSync(new URL('CHANGELOG.md', root), 'utf8')

const escape = (text) =>
  text.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c])
const inline = (text) =>
  escape(text.replace(/"([^"]*)"/g, '“$1”').replaceAll("'", '’'))
    .replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>')
    .replace(/\[([^\]]+)\]\((https:[^)\s]+)\)/g, '<a href="$2">$1</a>')

function render(lines) {
  const html = []
  let items = []
  const endList = () => {
    if (items.length) html.push(`<ul>\n${items.join('\n')}\n</ul>`)
    items = []
  }
  for (const line of lines.map((line) => line.trim()).filter(Boolean)) {
    const group = line.match(/^\*\*([^*]+)\*\*$/)
    if (line.startsWith('- ')) {
      items.push(`<li>${inline(line.slice(2))}</li>`)
      continue
    }
    endList()
    html.push(group ? `<h3>${inline(group[1])}</h3>` : `<p>${inline(line)}</p>`)
  }
  endList()
  return html.join('\n')
}

const [, ...sections] = markdown.split(/^## /m)
const releases = sections.map((section) => {
  const [version, ...lines] = section.split('\n')
  return { version: version.trim(), body: render(lines) }
})
if (!releases.length) throw new Error('CHANGELOG.md has no versions.')

const articles = releases.map(
  ({ version, body }) => `<article class="release" id="${escape(version)}">
<h2><a href="#${escape(version)}">${escape(version)}</a></h2>
<div class="changes">
${body}
</div>
</article>`,
)

const description = 'What’s new in each version of Sift, the Mac app that takes notes on your calls.'

writeFileSync(
  new URL('site/changelog.html', root),
  `<!DOCTYPE html>
<!-- Made by scripts/build-changelog.mjs from CHANGELOG.md. Edit those instead. -->
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>What’s new in Sift</title>
<meta name="description" content="${description}">
<link rel="canonical" href="https://siftnotes.xyz/changelog">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Sift">
<meta property="og:url" content="https://siftnotes.xyz/changelog">
<meta property="og:title" content="What’s new in Sift">
<meta property="og:description" content="${description}">
<meta property="og:image" content="https://siftnotes.xyz/images/og.png">
<meta name="twitter:card" content="summary_large_image">
<meta name="theme-color" content="#CFE4EC">
<link rel="icon" href="/images/icon.svg" type="image/svg+xml">
<link rel="preload" href="/fonts/bricolage-grotesque.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/style.css">
</head>
<body>
<a class="skip" href="#main">Skip to content</a>

<header class="top wrap">
  <a class="logo" href="/"><img src="/images/sift.svg" alt="Sift" width="93" height="48"></a>
  <nav aria-label="Main">
    <a href="/#how">How it works</a>
    <a href="/#privacy">Privacy</a>
    <a href="/#get">Get Sift</a>
  </nav>
</header>

<main id="main" class="changelog wrap">
<h1>What’s new in Sift</h1>
${articles.join('\n')}
</main>

<footer>
  <div class="wrap">
    <p class="left-out">Still sifting.</p>
    <p>Made by <a href="https://seanfisher.co">Sean Fisher</a>. <a href="https://github.com/srtfisher/sift">Sift on GitHub</a>. <a href="/llms.txt">For AI assistants</a></p>
  </div>
</footer>
</body>
</html>
`,
)

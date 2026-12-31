import type { ReactNode } from 'react'

type Block =
  | { kind: 'heading'; level: number; text: string }
  | { kind: 'paragraph'; text: string }
  | { kind: 'list'; ordered: boolean; items: { text: string; task: boolean; done: boolean }[] }

const ITEM = /^\s*(?:[-*+]|(\d+)[.)])\s+(.*)$/
const TASK = /^\[( |x|X)\]\s+(.*)$/

/** Splits the Markdown that Sift writes into headings, paragraphs and lists. */
export function parseBlocks(markdown: string): Block[] {
  const blocks: Block[] = []
  let paragraph: string[] = []
  const flush = () => {
    if (paragraph.length) blocks.push({ kind: 'paragraph', text: paragraph.join(' ') })
    paragraph = []
  }

  for (const line of markdown.split('\n')) {
    const heading = line.match(/^(#{1,6})\s+(.*)$/)
    const item = line.match(ITEM)
    if (heading) {
      flush()
      blocks.push({ kind: 'heading', level: heading[1].length, text: heading[2].trim() })
    } else if (item) {
      flush()
      const ordered = item[1] !== undefined
      const task = item[2].match(TASK)
      const entry = { text: task ? task[2] : item[2], task: task !== null, done: task !== null && task[1] !== ' ' }
      const last = blocks.at(-1)
      if (last?.kind === 'list' && last.ordered === ordered) last.items.push(entry)
      else blocks.push({ kind: 'list', ordered, items: [entry] })
    } else if (!line.trim()) {
      flush()
    } else {
      paragraph.push(line.trim())
    }
  }
  flush()
  return blocks
}

const INLINE = /(\*\*[^*]+\*\*|\*[^*\s][^*]*\*|`[^`]+`|\[[^\]]+\]\([^)\s]+\))/

/** Bold, italics, code and links. Everything else, including any HTML, is shown as plain text. */
export function inline(text: string): ReactNode[] {
  return text.split(INLINE).map((piece, index) => {
    if (piece.startsWith('**') && piece.endsWith('**') && piece.length > 4) return <strong key={index}>{piece.slice(2, -2)}</strong>
    if (piece.startsWith('`') && piece.endsWith('`') && piece.length > 2) return <code key={index}>{piece.slice(1, -1)}</code>
    if (piece.startsWith('*') && piece.endsWith('*') && piece.length > 2) return <em key={index}>{piece.slice(1, -1)}</em>
    const link = piece.match(/^\[([^\]]+)\]\(([^)\s]+)\)$/)
    if (link) {
      if (!/^(https?:\/\/|mailto:)/i.test(link[2])) return link[1]
      return (
        <a key={index} href={link[2]} target="_blank" rel="noopener noreferrer">
          {link[1]}
        </a>
      )
    }
    return piece
  })
}

/** Renders notes for reading. Action items keep Sift's round checkboxes but cannot be changed here. */
export function Markdown({ source }: { source: string }) {
  const blocks = parseBlocks(source)
  return (
    <>
      {blocks.map((block, index) => {
        if (block.kind === 'heading') {
          const Tag = block.level <= 2 ? 'h2' : 'h3'
          return <Tag key={index}>{inline(block.text)}</Tag>
        }
        if (block.kind === 'paragraph') {
          return (
            <p key={index} className={index === 0 ? 'summary' : undefined}>
              {inline(block.text)}
            </p>
          )
        }
        if (block.items.some(item => item.task)) {
          return (
            <div key={index} className="tasks">
              {block.items.map((item, i) => (
                <p key={i} className={'task' + (item.done ? ' done' : '')}>
                  <span className="circle" aria-hidden="true" />
                  <span>
                    <span className="sr-only">{item.done ? 'Done: ' : 'To do: '}</span>
                    {inline(item.text)}
                  </span>
                </p>
              ))}
            </div>
          )
        }
        const List = block.ordered ? 'ol' : 'ul'
        return (
          <List key={index}>
            {block.items.map((item, i) => (
              <li key={i}>{inline(item.text)}</li>
            ))}
          </List>
        )
      })}
    </>
  )
}

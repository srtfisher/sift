import { renderToStaticMarkup } from 'react-dom/server'
import { expect, test } from 'vitest'
import { Markdown, parseBlocks } from '../../resources/js/lib/markdown'

const notes = `The launch moves to Friday.

## Your action items

- [ ] Send the budget (due Thursday)
- [x] Share the staging link

## Decisions

- Launch on **Friday**
- See [the plan](https://example.com/plan)
`

test('reads the blocks Sift writes', () => {
  expect(parseBlocks(notes).map(block => block.kind)).toEqual(['paragraph', 'heading', 'list', 'heading', 'list'])
})

test('renders action items read-only with their state', () => {
  const html = renderToStaticMarkup(<Markdown source={notes} />)
  expect(html).toContain('<p class="summary">The launch moves to Friday.</p>')
  expect(html).toContain('<p class="task">')
  expect(html).toContain('<p class="task done">')
  expect(html).not.toContain('<input')
  expect(html).not.toContain('<button')
  expect(html).toContain('<strong>Friday</strong>')
  expect(html).toContain('<a href="https://example.com/plan" target="_blank" rel="noopener noreferrer">the plan</a>')
})

test('renderNotes never emits raw HTML', () => {
  const html = renderToStaticMarkup(
    <Markdown source={'<script>alert(1)</script>\n\n- <img src=x onerror=alert(1)>\n\n[click](javascript:alert(1))'} />,
  )
  expect(html).not.toContain('<script>')
  expect(html).not.toContain('<img')
  expect(html).not.toContain('javascript:')
  expect(html).toContain('&lt;script&gt;')
  expect(html).toContain('click')
})

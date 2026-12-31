import { expect, test } from 'vitest'
import { buildSharedCopy, shareUrl } from '../../resources/js/lib/share'
import type { Meeting } from '../../resources/js/lib/vault'

const meeting: Meeting = {
  id: 'm-1',
  title: 'Northwind website launch',
  started_at: 1798000000000,
  duration_minutes: 32,
  app: 'Zoom',
  attendees: [{ name: 'Priya Shah', email: 'priya@example.com' }],
  location: 'Room 4',
  tags: ['northwind'],
  has_open_items: true,
  snippet: null,
}

const notes = `The launch moves to Friday.

## Your action items

- [ ] Send the budget

## Decisions

- Launch on Friday

## Everyone else

- [ ] **Marcus:** Finish testing

## Open questions

- Who is on call?
`

test('the shared copy has only the summary and decisions by default', () => {
  const copy = buildSharedCopy(meeting, notes, { actionItems: false })

  expect(copy).toEqual({
    title: 'Northwind website launch',
    started_at: 1798000000000,
    duration_minutes: 32,
    markdown: 'The launch moves to Friday.\n\n## Decisions\n\n- Launch on Friday\n',
  })
})

test('action items appear only when chosen', () => {
  const copy = buildSharedCopy(meeting, notes, { actionItems: true })

  expect(copy.markdown).toBe(
    'The launch moves to Friday.\n\n## Action items\n\n- [ ] Send the budget\n\n## Decisions\n\n- Launch on Friday\n\n## Follow-ups\n\n- [ ] **Marcus:** Finish testing\n',
  )
})

test('open questions, attendees and tags never appear', () => {
  const text = JSON.stringify(buildSharedCopy(meeting, notes, { actionItems: true }))

  expect(text).not.toContain('Who is on call')
  expect(text).not.toContain('priya@example.com')
  expect(text).not.toContain('Priya Shah')
  expect(text).not.toContain('northwind"')
  expect(text).not.toContain('Room 4')
  expect(text).not.toContain('Zoom')
})

test('notes with no headings share only their opening text', () => {
  expect(buildSharedCopy(meeting, 'Just a summary.\n', { actionItems: true }).markdown).toBe('Just a summary.\n')
})

test('the share URL keeps the key after the #', () => {
  const url = new URL(shareUrl('https://example.com', 'c2hhcmUtaWQtMDAwMDAwMQ', new Uint8Array(32).fill(255)))

  expect(url.pathname).toBe('/s/c2hhcmUtaWQtMDAwMDAwMQ')
  expect(url.search).toBe('')
  expect(url.hash).toBe('#' + '_'.repeat(42) + '8')
})

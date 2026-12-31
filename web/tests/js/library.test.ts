import { readFileSync } from 'node:fs'
import { beforeAll, expect, test } from 'vitest'
import type { Account } from '../../resources/js/lib/api'
import { ApiError } from '../../resources/js/lib/api'
import { toBase64, utf8 } from '../../resources/js/lib/bytes'
import { dayLabel } from '../../resources/js/lib/dates'
import { fileName, notesMarkdown } from '../../resources/js/lib/export'
import { matches } from '../../resources/js/lib/search'
import { parseTranscript } from '../../resources/js/lib/transcript'
import { Vault, WrongPassphrase, type Meeting } from '../../resources/js/lib/vault'
import * as seal from '../../resources/js/seal/pkg/sift_seal.js'

const account: Account = { id: 'acct-1', email: 'priya@example.com', has_key: true, generation: 1, bytes_used: 0, bytes_limit: 1 }
const key = new Uint8Array(32).fill(7)
let wrap: string

beforeAll(() => {
  seal.initSync({ module: readFileSync(new URL('../../resources/js/seal/pkg/sift_seal_bg.wasm', import.meta.url)) })
  wrap = seal.wrapMasterKey(key, 'correct horse battery', 1)
})

const sealedPart = (meeting: string, part: string, value: string) => toBase64(seal.sealItem(key, account.id, meeting, part, utf8(value)))

function server(routes: Record<string, unknown>) {
  return async <T>(_method: string, path: string): Promise<T> => {
    if (!(path in routes)) throw new ApiError(404, undefined)
    return routes[path] as T
  }
}

test('unlock shows an error for a wrong passphrase', async () => {
  const fetch = server({ '/key': JSON.parse(wrap) })

  await expect(Vault.unlock(account, 'not the passphrase', seal, fetch)).rejects.toBeInstanceOf(WrongPassphrase)
  await expect(Vault.unlock(account, 'correct horse battery', seal, fetch)).resolves.toBeInstanceOf(Vault)
})

test('metas are opened and sorted newest first', async () => {
  const meta = (title: string, started_at: number) => JSON.stringify({ title, started_at, tags: ['team'], attendees: [{ name: 'Priya Shah' }] })
  const vault = new Vault(
    account,
    key,
    seal,
    server({
      '/metas': {
        metas: [
          { meeting: 'm-old', version: 1, generation: 1, sealed: sealedPart('m-old', 'meta', meta('Older', 1000)) },
          { meeting: 'm-new', version: 1, generation: 1, sealed: sealedPart('m-new', 'meta', meta('Newer', 2000)) },
          { meeting: 'm-swapped', version: 1, generation: 1, sealed: sealedPart('m-other', 'meta', meta('Swapped in', 3000)) },
        ],
      },
    }),
  )

  const meetings = await vault.meetings()

  expect(meetings.map(meeting => meeting.title)).toEqual(['Newer', 'Older'])
  expect(meetings[0]).toMatchObject({ id: 'm-new', tags: ['team'], duration_minutes: null, has_open_items: false })
})

test('a part is opened, and a missing one is null', async () => {
  const vault = new Vault(
    account,
    key,
    seal,
    server({ '/items/m-1/notes': { version: 1, generation: 1, sealed: sealedPart('m-1', 'notes', 'The launch moves to Friday.') } }),
  )

  expect(await vault.part('m-1', 'notes')).toBe('The launch moves to Friday.')
  expect(await vault.part('m-1', 'my-notes')).toBeNull()
})

test('parseTranscript reads speaker, time and text', () => {
  const lines = parseTranscript(
    '**Priya Shah** 0:08\nAre we still on for Friday?\nThe client wants a newsletter.\n\n**Speaker 2** 1:04:12 (may be echo)\nYes.\n',
  )

  expect(lines).toEqual([
    { speaker: 'Priya Shah', time: '0:08', text: 'Are we still on for Friday? The client wants a newsletter.', echo: false },
    { speaker: 'Speaker 2', time: '1:04:12', text: 'Yes.', echo: true },
  ])
})

const meeting: Meeting = {
  id: 'm-1',
  title: 'Northwind website launch',
  started_at: new Date(2026, 11, 22, 14, 0).getTime(),
  duration_minutes: 32,
  app: 'Zoom',
  attendees: [{ name: 'Priya Shah', email: 'priya@example.com' }, { name: 'Marcus Lane' }],
  location: null,
  tags: ['northwind', 'website-launch'],
  has_open_items: true,
  snippet: 'The launch moves to Friday.',
}

test('matches handles @person and #tag', () => {
  expect(matches(meeting, '')).toBe(true)
  expect(matches(meeting, 'northwind friday')).toBe(true)
  expect(matches(meeting, '@priya')).toBe(true)
  expect(matches(meeting, '@northwind')).toBe(false)
  expect(matches(meeting, '#website')).toBe(true)
  expect(matches(meeting, '#priya')).toBe(false)
  expect(matches(meeting, 'rollback')).toBe(false)
  expect(matches(meeting, 'rollback', 'We agreed on a rollback plan.')).toBe(true)
})

test('notes export prepends the title', () => {
  const markdown = notesMarkdown(meeting, 'The launch moves to Friday.\n\n## Decisions\n\n- Launch on Friday\n')

  expect(markdown).toBe(
    '# Northwind website launch\n\nTuesday, December 22, 2026 at 2:00 PM · 32 min\n\nThe launch moves to Friday.\n\n## Decisions\n\n- Launch on Friday\n',
  )
  expect(fileName(meeting)).toBe('northwind-website-launch.md')
  expect(fileName({ ...meeting, title: '1:1 — Marcus' }, '-transcript')).toBe('1-1-marcus-transcript.md')
})

test('days are labeled relative to today', () => {
  const now = new Date(2026, 11, 31, 9, 0).getTime()

  expect(dayLabel(new Date(2026, 11, 31, 8, 0).getTime(), now)).toBe('Today')
  expect(dayLabel(new Date(2026, 11, 30, 23, 0).getTime(), now)).toBe('Yesterday')
  expect(dayLabel(new Date(2026, 11, 22, 14, 0).getTime(), now)).toBe('Tuesday, Dec 22')
  expect(dayLabel(null, now)).toBe('Undated')
})

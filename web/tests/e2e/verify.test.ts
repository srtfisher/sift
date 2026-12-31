// The browser's half of the end-to-end test, run by scripts/e2e-sync.sh after the Mac's half.
// It unlocks the same account with the passphrase and checks that what the Mac synced
// opens to exactly what the Mac had.
import { readFileSync } from 'node:fs'
import { beforeAll, expect, test } from 'vitest'
import { api, ApiError, type Account } from '../../resources/js/lib/api'
import { Vault, WrongPassphrase } from '../../resources/js/lib/vault'
import * as seal from '../../resources/js/seal/pkg/sift_seal.js'

const base = process.env.SIFT_E2E_SERVER!
const token = process.env.SIFT_E2E_TOKEN!
const expected = JSON.parse(readFileSync(process.env.SIFT_E2E_OUT!, 'utf8'))

beforeAll(() => {
  seal.initSync({ module: readFileSync(new URL('../../resources/js/seal/pkg/sift_seal_bg.wasm', import.meta.url)) })
  // The library code calls same-origin paths with a session cookie. Here it gets a token instead.
  const realFetch = globalThis.fetch
  globalThis.fetch = (input, init = {}) =>
    realFetch(base + String(input), { ...init, credentials: undefined, headers: { ...(init.headers as object), Authorization: 'Bearer ' + token } })
  Object.assign(globalThis, { document: { cookie: '' } })
})

test('what the Mac synced opens in the browser build to what the Mac had', async () => {
  const account = await api<Account>('GET', '/account')
  expect(account).toMatchObject({ email: expected.email, has_key: true })

  await expect(Vault.unlock(account, 'definitely the wrong one', seal, api)).rejects.toBeInstanceOf(WrongPassphrase)
  const vault = await Vault.unlock(account, expected.passphrase, seal, api)

  const meetings = await vault.meetings()
  expect(meetings.map(meeting => meeting.id).sort()).toEqual(expected.meetings.map((meeting: { id: string }) => meeting.id).sort())

  for (const want of expected.meetings) {
    const got = meetings.find(meeting => meeting.id === want.id)!
    expect(got).toMatchObject({
      title: want.title,
      duration_minutes: want.duration_minutes,
      tags: want.tags,
      has_open_items: want.has_open_items,
      app: 'Zoom',
    })
    expect(got.attendees.map(person => person.name)).toEqual(want.attendees)
    expect(await vault.part(want.id, 'notes')).toBe(want.notes)
    expect(await vault.part(want.id, 'transcript')).toBe(want.transcript)
    expect(await vault.part(want.id, 'my-notes')).toBeNull()
  }

  for (const id of expected.deleted) {
    await expect(api('GET', `/items/${id}/notes`)).rejects.toSatisfy(error => error instanceof ApiError && error.status === 410)
  }
})

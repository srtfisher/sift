// Fills an account with made-up meetings, sealed the same way the Mac seals real ones.
// For local development only:
//   node scripts/seed-demo.ts http://127.0.0.1:8000 <device token> "<passphrase>"
import { readFileSync } from 'node:fs'
import { samples } from '../resources/js/lib/sample.ts'
import * as seal from '../resources/js/seal/pkg/sift_seal.js'

const [base, token, passphrase] = process.argv.slice(2)
if (!base || !token || !passphrase) {
  console.error('Usage: node scripts/seed-demo.ts <server address> <device token> "<passphrase>"')
  process.exit(1)
}

seal.initSync({ module: readFileSync(new URL('../resources/js/seal/pkg/sift_seal_bg.wasm', import.meta.url)) })

async function call(method: string, path: string, body?: unknown, headers: Record<string, string> = {}) {
  const response = await fetch(base + '/api/v1' + path, {
    method,
    headers: { Accept: 'application/json', Authorization: 'Bearer ' + token, 'Content-Type': 'application/json', ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  })
  return { status: response.status, body: response.status === 204 ? null : await response.json().catch(() => null) }
}

const account = (await call('GET', '/account')).body
let key: Uint8Array
if (account.has_key) {
  key = seal.unwrapMasterKey(JSON.stringify((await call('GET', '/key')).body), passphrase)
} else {
  key = seal.generateMasterKey()
  await call('PUT', '/key', JSON.parse(seal.wrapMasterKey(key, passphrase, 1)))
}

const existing = new Map<string, Map<string, number>>()
for (const meeting of (await call('GET', '/items')).body.meetings) {
  existing.set(meeting.id, new Map(meeting.parts.map((part: { part: string; version: number }) => [part.part, part.version])))
}

for (const sample of samples()) {
  const parts = { meta: JSON.stringify(sample.meta), notes: sample.notes, transcript: sample.transcript }
  for (const [part, value] of Object.entries(parts)) {
    const sealed = seal.sealItem(key, account.id, sample.id, part, new TextEncoder().encode(value))
    const version = existing.get(sample.id)?.get(part)
    const result = await call(
      'PUT',
      `/items/${sample.id}/${part}`,
      { sealed: Buffer.from(sealed).toString('base64'), generation: 1 },
      { 'If-Match': version === undefined ? '*' : String(version) },
    )
    if (result.status !== 200) throw new Error(`${sample.meta.title} ${part}: ${result.status} ${JSON.stringify(result.body)}`)
  }
  console.log('Synced', sample.meta.title)
}

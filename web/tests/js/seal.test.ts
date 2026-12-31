import { readFileSync } from 'node:fs'
import { beforeAll, expect, test } from 'vitest'
import * as seal from '../../resources/js/seal/pkg/sift_seal.js'

const vectors = JSON.parse(readFileSync(new URL('../../../seal/tests/vectors.json', import.meta.url), 'utf8'))
const bytes = (text: string) => new Uint8Array(Buffer.from(text, 'base64url'))
const text = (data: Uint8Array) => Buffer.from(data).toString('utf8')

beforeAll(() => {
  seal.initSync({ module: readFileSync(new URL('../../resources/js/seal/pkg/sift_seal_bg.wasm', import.meta.url)) })
})

test('opens every shared vector', () => {
  const key = bytes(vectors.master_key)
  expect(vectors.items.length).toBeGreaterThan(0)
  for (const item of vectors.items) {
    expect(text(seal.openItem(key, item.account, item.meeting, item.part, bytes(item.sealed)))).toBe(item.plaintext)
  }
  const { share } = vectors
  expect(text(seal.openShare(bytes(share.key), share.id, bytes(share.sealed)))).toBe(share.plaintext)
})

test('opens the shared key wrap, and only with its passphrase', () => {
  const wrap = JSON.stringify(vectors.wrap.wrap)
  expect(seal.unwrapMasterKey(wrap, vectors.wrap.passphrase)).toEqual(bytes(vectors.master_key))
  expect(() => seal.unwrapMasterKey(wrap, 'not the passphrase')).toThrow('WrongPassphrase')
})

test('round-trips a key wrap', () => {
  const key = seal.generateMasterKey()
  const wrap = seal.wrapMasterKey(key, 'a long enough phrase', 1)
  expect(JSON.parse(wrap).kdf).toEqual({ mem_kib: 65536, passes: 3, lanes: 1 })
  expect(seal.unwrapMasterKey(wrap, 'a long enough phrase')).toEqual(key)
  expect(() => seal.wrapMasterKey(key, 'too short', 1)).toThrow('PassphraseTooShort')
})

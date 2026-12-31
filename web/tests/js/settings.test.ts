import { readFileSync } from 'node:fs'
import { beforeAll, expect, test } from 'vitest'
import { confirmsDeletion, rewrap } from '../../resources/js/lib/settings'
import * as seal from '../../resources/js/seal/pkg/sift_seal.js'

beforeAll(() => {
  seal.initSync({ module: readFileSync(new URL('../../resources/js/seal/pkg/sift_seal_bg.wasm', import.meta.url)) })
})

test('changing the passphrase re-wraps the same master key', () => {
  const key = seal.generateMasterKey()
  const before = seal.wrapMasterKey(key, 'the old passphrase', 3)

  const after = rewrap(seal, key, 'a brand new passphrase', 3)

  expect(seal.unwrapMasterKey(before, 'the old passphrase')).toEqual(key)
  expect(seal.unwrapMasterKey(JSON.stringify(after), 'a brand new passphrase')).toEqual(key)
  expect(() => seal.unwrapMasterKey(JSON.stringify(after), 'the old passphrase')).toThrow('WrongPassphrase')
  expect(after.generation).toBe(3)
})

test('a new passphrase must be at least 4 characters', () => {
  expect(() => rewrap(seal, seal.generateMasterKey(), 'abc', 1)).toThrow('PassphraseTooShort')
})

test('delete everything needs the exact email', () => {
  expect(confirmsDeletion('priya@example.com', 'priya@example.com')).toBe(true)
  expect(confirmsDeletion('priya@example.com', ' Priya@Example.com ')).toBe(true)
  expect(confirmsDeletion('priya@example.com', 'priya@example.co')).toBe(false)
  expect(confirmsDeletion('priya@example.com', '')).toBe(false)
})

test('strength grows with length and variety, as it does on the Mac', async () => {
  const { strength } = await import('../../resources/js/lib/strength')

  expect(strength('')).toBeNull()
  expect(strength('abcd')?.level).toBe(1)
  expect(strength('aaaaaaaaaaaaaaaa')?.level).toBe(1)
  expect(strength('blue-kite7')?.level).toBe(2)
  expect(strength('correct horse')?.level).toBe(3)
  expect(strength('correct horse battery staple')?.level).toBe(4)
})

import type { Seal } from './seal'

export type KeyWrap = { v: number; generation: number; kdf: { mem_kib: number; passes: number; lanes: number }; salt: string; sealed: string }

/** Seals the same master key under a new passphrase. No notes need to be sent again. */
export function rewrap(seal: Pick<Seal, 'wrapMasterKey'>, key: Uint8Array, passphrase: string, generation: number): KeyWrap {
  return JSON.parse(seal.wrapMasterKey(key, passphrase, generation))
}

export function confirmsDeletion(email: string, typed: string): boolean {
  return typed.trim().toLowerCase() === email.toLowerCase()
}

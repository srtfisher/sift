export type Strength = { level: 1 | 2 | 3 | 4; label: string }

const LABELS = [
  'Weak. Easy to guess if the server’s data ever leaked.',
  'Fair. A few more words would help.',
  'Good.',
  'Strong.',
] as const

/**
 * A rough guide to how hard a passphrase is to guess, from its length and variety.
 * It advises and never blocks. The Mac app uses the same thresholds.
 */
export function strength(passphrase: string): Strength | null {
  if (!passphrase) return null
  let pool = 0
  if (/\p{Ll}/u.test(passphrase)) pool += 26
  if (/\p{Lu}/u.test(passphrase)) pool += 26
  if (/\p{N}/u.test(passphrase)) pool += 10
  if (/[^\p{L}\p{N}]/u.test(passphrase)) pool += 20
  const characters = [...passphrase]
  const length = Math.min(characters.length, new Set(characters).size * 2)
  const bits = length * Math.log2(Math.max(pool, 2))
  const level = bits < 35 ? 1 : bits < 60 ? 2 : bits < 85 ? 3 : 4
  return { level, label: LABELS[level - 1] }
}

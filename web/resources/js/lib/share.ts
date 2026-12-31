import { api } from './api'
import { fromBase64, text, toBase64, toBase64Url, utf8 } from './bytes'
import type { Seal } from './seal'
import type { Meeting, Vault } from './vault'

/** What a public link shows. It is built in the browser and sealed before it is uploaded. */
export type SharedCopy = { title: string; started_at: number | null; duration_minutes: number | null; markdown: string }

export type ShareLink = { id: string; meeting: string; key: Uint8Array; actionItems: boolean }

const ALWAYS = new Map([['decisions', 'Decisions']])
const WITH_ACTION_ITEMS = new Map([
  ['your action items', 'Action items'],
  ['action items', 'Action items'],
  ['everyone else', 'Follow-ups'],
])

/**
 * Picks the parts of the notes a link may show: the opening summary and the decisions,
 * plus action items when asked. Every other section is left out, as are the attendees,
 * tags, place and app.
 */
export function buildSharedCopy(meeting: Meeting, notes: string, options: { actionItems: boolean }): SharedCopy {
  const sections: string[] = []
  let keep = true
  let current: string[] = []
  const flush = () => {
    const body = current.join('\n').trim()
    if (keep && body) sections.push(body)
    current = []
  }

  for (const line of notes.split('\n')) {
    const heading = line.match(/^##\s+(.*)$/)
    if (!heading) {
      current.push(line)
      continue
    }
    flush()
    const name = heading[1].trim().toLowerCase()
    const title = ALWAYS.get(name) ?? (options.actionItems ? WITH_ACTION_ITEMS.get(name) : undefined)
    keep = title !== undefined
    if (title) current.push(`## ${title}`)
  }
  flush()

  return {
    title: meeting.title,
    started_at: meeting.started_at,
    duration_minutes: meeting.duration_minutes,
    markdown: sections.join('\n\n') + '\n',
  }
}

export function shareUrl(origin: string, id: string, key: Uint8Array): string {
  return `${origin}/s/${id}#${toBase64Url(key)}`
}

type OwnerRecord = { meeting: string; key: string; actionItems: boolean }

/** The owner's links, read from the copies of each key sealed under the master key. */
export async function listShares(vault: Vault, seal: Seal): Promise<ShareLink[]> {
  const { shares } = await api<{ shares: { id: string; meeting: string; owner_sealed: string }[] }>('GET', '/shares')
  const links: ShareLink[] = []
  for (const share of shares) {
    try {
      const record: OwnerRecord = JSON.parse(text(seal.openShareOwner(vault.key, vault.account.id, share.id, fromBase64(share.owner_sealed))))
      links.push({ id: share.id, meeting: share.meeting, key: fromBase64(record.key), actionItems: record.actionItems })
    } catch {
      continue
    }
  }
  return links
}

/** Creates a link, or replaces the copy behind an existing one so its address stays the same. */
export async function saveShare(vault: Vault, seal: Seal, meeting: Meeting, notes: string, actionItems: boolean, existing?: ShareLink): Promise<ShareLink> {
  const link: ShareLink = existing
    ? { ...existing, actionItems }
    : { id: toBase64Url(crypto.getRandomValues(new Uint8Array(16))), meeting: meeting.id, key: seal.generateShareKey(), actionItems }
  const copy = buildSharedCopy(meeting, notes, { actionItems })
  const owner: OwnerRecord = { meeting: meeting.id, key: toBase64Url(link.key), actionItems }

  await api('PUT', `/shares/${link.id}`, {
    meeting: meeting.id,
    sealed: toBase64(seal.sealShare(link.key, link.id, utf8(JSON.stringify(copy)))),
    owner_sealed: toBase64(seal.sealShareOwner(vault.key, vault.account.id, link.id, utf8(JSON.stringify(owner)))),
  })
  return link
}

export function revokeShare(id: string): Promise<void> {
  return api('DELETE', `/shares/${id}`)
}

/** Opens a public link's copy with the key from the address. Null when it is gone or the key is wrong. */
export async function openShare(seal: Seal, id: string, key: string): Promise<SharedCopy | null> {
  try {
    const { sealed } = await api<{ sealed: string }>('GET', `/public/shares/${id}`)
    return JSON.parse(text(seal.openShare(fromBase64(key), id, fromBase64(sealed))))
  } catch {
    return null
  }
}

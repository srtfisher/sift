import { api } from './api'
import { toBase64Url } from './bytes'
import type { Meeting } from './vault'

/** What a public link shows. It is built in the browser and uploaded unsealed, so anyone with the link can read it. */
export type SharedCopy = { title: string; started_at: number | null; duration_minutes: number | null; markdown: string }

export type ShareLink = { id: string; meeting: string; actionItems: boolean }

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

export function shareUrl(origin: string, id: string): string {
  return `${origin}/s/${id}`
}

export async function listShares(): Promise<ShareLink[]> {
  const { shares } = await api<{ shares: { id: string; meeting: string; action_items: boolean }[] }>('GET', '/shares')
  return shares.map(share => ({ id: share.id, meeting: share.meeting, actionItems: share.action_items }))
}

/** Creates a link, or replaces the copy behind an existing one so its address stays the same. */
export async function saveShare(meeting: Meeting, notes: string, actionItems: boolean, existing?: ShareLink): Promise<ShareLink> {
  const id = existing?.id ?? toBase64Url(crypto.getRandomValues(new Uint8Array(16)))
  await api('PUT', `/shares/${id}`, {
    meeting: meeting.id,
    action_items: actionItems,
    ...buildSharedCopy(meeting, notes, { actionItems }),
  })
  return { id, meeting: meeting.id, actionItems }
}

export function revokeShare(id: string): Promise<void> {
  return api('DELETE', `/shares/${id}`)
}

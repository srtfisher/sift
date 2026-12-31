import { ApiError, type Account, type PartName, type SealedMeta, type SealedPart } from './api'
import { fromBase64, text } from './bytes'
import type { Seal } from './seal'

/** What the Mac seals as a meeting's `meta` part. */
export type Meta = {
  title: string
  started_at: number | null
  duration_minutes: number | null
  app: string | null
  attendees: { name: string; email?: string | null }[]
  location: string | null
  tags: string[]
  has_open_items: boolean
  snippet: string | null
}

export type Meeting = Meta & { id: string }

type Fetch = <T>(method: string, path: string, body?: unknown) => Promise<T>

export class WrongPassphrase extends Error {}

/**
 * An unlocked library: the account's master key, held in memory, and the calls that use it.
 */
export class Vault {
  constructor(
    readonly account: Account,
    readonly key: Uint8Array,
    private seal: Seal,
    private fetch: Fetch,
  ) {}

  /** Opens the vault with a passphrase. Throws WrongPassphrase when it does not fit. */
  static async unlock(account: Account, passphrase: string, seal: Seal, fetch: Fetch): Promise<Vault> {
    const wrap = await fetch<unknown>('GET', '/key')
    try {
      return new Vault(account, seal.unwrapMasterKey(JSON.stringify(wrap), passphrase), seal, fetch)
    } catch (error) {
      if (error instanceof Error && error.message === 'WrongPassphrase') throw new WrongPassphrase()
      throw error
    }
  }

  /** Every meeting's details, newest first. A meeting that cannot be opened is left out. */
  async meetings(): Promise<Meeting[]> {
    const { metas } = await this.fetch<{ metas: SealedMeta[] }>('GET', '/metas')
    const meetings: Meeting[] = []
    for (const meta of metas) {
      try {
        meetings.push({ ...normalize(JSON.parse(this.open(meta.meeting, 'meta', meta.sealed))), id: meta.meeting })
      } catch {
        continue
      }
    }
    return meetings.sort((a, b) => (b.started_at ?? 0) - (a.started_at ?? 0))
  }

  /** A part's text, or null when the meeting has no such part. */
  async part(meeting: string, part: PartName): Promise<string | null> {
    try {
      const { sealed } = await this.fetch<SealedPart>('GET', `/items/${meeting}/${part}`)
      return this.open(meeting, part, sealed)
    } catch (error) {
      if (error instanceof ApiError && error.status === 404) return null
      throw error
    }
  }

  private open(meeting: string, part: PartName, sealed: string): string {
    return text(this.seal.openItem(this.key, this.account.id, meeting, part, fromBase64(sealed)))
  }
}

function normalize(meta: Partial<Meta>): Meta {
  return {
    title: typeof meta.title === 'string' && meta.title ? meta.title : 'Untitled meeting',
    started_at: typeof meta.started_at === 'number' ? meta.started_at : null,
    duration_minutes: typeof meta.duration_minutes === 'number' ? meta.duration_minutes : null,
    app: meta.app ?? null,
    attendees: Array.isArray(meta.attendees) ? meta.attendees.filter(person => typeof person?.name === 'string') : [],
    location: meta.location ?? null,
    tags: Array.isArray(meta.tags) ? meta.tags.filter(tag => typeof tag === 'string') : [],
    has_open_items: meta.has_open_items === true,
    snippet: meta.snippet ?? null,
  }
}

import { Check, Copy, ExternalLink, Globe2, Link2, LockKeyhole, RefreshCw } from 'lucide-react'
import { useState } from 'react'
import { shareUrl, type ShareLink } from '../lib/share'
import type { Meeting } from '../lib/vault'

export function SharePanel({
  meeting,
  link,
  ready,
  save,
  revoke,
}: {
  meeting: Meeting
  link?: ShareLink
  ready: boolean
  save: (actionItems: boolean) => Promise<void>
  revoke: () => Promise<void>
}) {
  const [actionItems, setActionItems] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [copied, setCopied] = useState(false)
  const [updated, setUpdated] = useState(false)
  const url = link ? shareUrl(location.origin, link.id) : ''

  async function run(action: () => Promise<void>, after?: () => void) {
    setBusy(true)
    setError('')
    try {
      await action()
      after?.()
    } catch {
      setError('Couldn’t update the link. Check your connection and try again.')
    }
    setBusy(false)
  }

  return (
    <>
      <h2>Share note</h2>
      <p>{meeting.title}</p>
      {link ? (
        <>
          <h3>
            <Globe2 />
            Anyone with the link can read
          </h3>
          <p>
            The shared copy has the title, date, summary and decisions{link.actionItems ? ', plus action items and follow-ups' : ' only'}. It
            opens without signing in and isn’t encrypted. AI assistants can read it too: paste the link into a chat.
          </p>
          <div className="link-row">
            <input aria-label="Share link" readOnly value={url} onFocus={event => event.target.select()} />
            <button
              className="primary"
              onClick={async () => {
                try {
                  await navigator.clipboard.writeText(url)
                  setCopied(true)
                } catch {
                  setError('Select the link and copy it yourself.')
                }
              }}
            >
              {copied ? <Check /> : <Copy />}
              {copied ? 'Copied' : 'Copy link'}
            </button>
          </div>
          <div className="row">
            <a className="text-button" target="_blank" rel="noopener" href={url}>
              View shared note <ExternalLink />
            </a>
            <button className="danger" disabled={busy} onClick={() => run(revoke)}>
              Revoke link
            </button>
          </div>
          <button
            className="text-button"
            disabled={busy || !ready}
            onClick={() => run(() => save(link.actionItems), () => setUpdated(true))}
          >
            {updated ? <Check /> : <RefreshCw />}
            {updated ? 'Shared copy updated' : 'Update the shared copy with the latest notes'}
          </button>
          <small>The shared copy is a snapshot. It doesn’t change when your notes do, unless you update it.</small>
        </>
      ) : (
        <>
          <h3>
            <LockKeyhole />
            Private
          </h3>
          <p>
            Create a read-only copy with the title, date, summary and decisions. Anyone with the link can read it. The transcript, the people
            and the tags are never included. Your synced notes stay encrypted, but this copy isn’t.
          </p>
          <label className="check-row">
            <input type="checkbox" checked={actionItems} onChange={event => setActionItems(event.target.checked)} />
            Include action items and follow-ups
          </label>
          <button className="primary wide" disabled={busy || !ready} onClick={() => run(() => save(actionItems))}>
            <Link2 />
            Create public link
          </button>
          <small>Revoking a link deletes the shared copy. Copies people already saved are theirs.</small>
        </>
      )}
      {error && <p role="alert">{error}</p>}
    </>
  )
}

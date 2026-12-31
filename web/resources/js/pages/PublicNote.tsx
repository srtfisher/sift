import { Head } from '@inertiajs/react'
import { CalendarDays, Clock3, Globe2 } from 'lucide-react'
import { useEffect, useState } from 'react'
import { ExportPanel } from '../components/ExportPanel'
import { fullDate, timeLabel } from '../lib/dates'
import { fileName, notesMarkdown } from '../lib/export'
import { Markdown } from '../lib/markdown'
import { loadSeal } from '../lib/seal'
import { openShare, type SharedCopy } from '../lib/share'

export default function PublicNote({ id, marketing }: { id: string; marketing: boolean }) {
  const [copy, setCopy] = useState<SharedCopy | null>()
  const home = marketing ? '/' : 'https://siftnotes.xyz/'

  useEffect(() => {
    let active = true
    const key = location.hash.slice(1)
    async function open() {
      const opened = key ? await openShare(await loadSeal(), id, key) : null
      if (active) setCopy(opened)
    }
    open()
    window.addEventListener('focus', open)
    return () => {
      active = false
      window.removeEventListener('focus', open)
    }
  }, [id])

  const meeting = copy && {
    id,
    title: copy.title,
    started_at: copy.started_at,
    duration_minutes: copy.duration_minutes,
    app: null,
    attendees: [],
    location: null,
    tags: [],
    has_open_items: false,
    snippet: null,
  }

  return (
    <main className="public">
      <Head title={copy?.title ?? 'Shared note'} />
      <header>
        <a href={home}>
          <img className="logo" src="/images/sift.svg" alt="Sift" />
        </a>
        <a className="primary" href={home}>
          Get Sift
        </a>
      </header>
      <div className="paper">
        {copy && meeting ? (
          <>
            <div className="status">
              <Globe2 />
              Shared note · Read only
            </div>
            <article>
              <h1>{copy.title}</h1>
              <div className="meta">
                {copy.started_at !== null && (
                  <span>
                    <CalendarDays />
                    {fullDate(copy.started_at)} at {timeLabel(copy.started_at)}
                  </span>
                )}
                {copy.duration_minutes !== null && (
                  <span>
                    <Clock3 />
                    {copy.duration_minutes} min
                  </span>
                )}
              </div>
              <div className="notes">
                <Markdown source={copy.markdown} />
              </div>
            </article>
            <ExportPanel content={notesMarkdown(meeting, copy.markdown)} name={fileName(meeting)} />
          </>
        ) : (
          <h2>{copy === undefined ? 'Opening note…' : 'This link is no longer available.'}</h2>
        )}
      </div>
    </main>
  )
}

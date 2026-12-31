import { Head, router } from '@inertiajs/react'
import { CalendarDays, Clock3, Globe2 } from 'lucide-react'
import { useEffect } from 'react'
import { ExportPanel } from '../components/ExportPanel'
import { fullDate, timeLabel } from '../lib/dates'
import { fileName, notesMarkdown } from '../lib/export'
import { Markdown } from '../lib/markdown'
import type { SharedCopy } from '../lib/share'

export default function PublicNote({ id, marketing, note: copy }: { id: string; marketing: boolean; note: SharedCopy | null }) {
  const home = marketing ? '/' : 'https://siftnotes.xyz/'

  useEffect(() => {
    const refresh = () => router.reload({ only: ['note'] })
    window.addEventListener('focus', refresh)
    return () => window.removeEventListener('focus', refresh)
  }, [])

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
          <h2>This link is no longer available.</h2>
        )}
      </div>
    </main>
  )
}

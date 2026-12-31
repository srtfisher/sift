import { CalendarDays, ChevronDown, Clock3, MapPin, Video } from 'lucide-react'
import { useState } from 'react'
import { fullDate, timeLabel } from '../lib/dates'
import { Markdown } from '../lib/markdown'
import { parseTranscript } from '../lib/transcript'
import type { Meeting } from '../lib/vault'
import { Avatar } from './Avatar'

export type Opened = { notes: string | null; transcript: string | null; myNotes: string | null }

export function Reader({
  meeting,
  opened,
  transcript,
  search,
}: {
  meeting: Meeting
  opened: Opened | 'loading' | 'error'
  transcript: boolean
  search?: (query: string) => void
}) {
  const [showPeople, setShowPeople] = useState(false)

  return (
    <article>
      <h1>{meeting.title}</h1>
      <div className="meta">
        {meeting.started_at !== null && (
          <span>
            <CalendarDays />
            {fullDate(meeting.started_at)} at {timeLabel(meeting.started_at)}
          </span>
        )}
        {meeting.duration_minutes !== null && (
          <span>
            <Clock3 />
            {meeting.duration_minutes} min
          </span>
        )}
        {meeting.app && (
          <span>
            <Video />
            {meeting.app}
          </span>
        )}
        {meeting.location && (
          <span>
            <MapPin />
            {meeting.location}
          </span>
        )}
      </div>
      {search && (meeting.attendees.length > 0 || meeting.tags.length > 0) && (
        <div className="details">
          {meeting.attendees.length > 0 && (
            <div
              className="relative"
              onKeyDown={event => {
                if (event.key === 'Escape') setShowPeople(false)
              }}
            >
              <button className="attendees" aria-expanded={showPeople} onClick={() => setShowPeople(!showPeople)}>
                <span className="faces">
                  {meeting.attendees.slice(0, 4).map(person => (
                    <Avatar key={person.name} name={person.name} />
                  ))}
                </span>
                {meeting.attendees.length} {meeting.attendees.length === 1 ? 'person' : 'people'} <ChevronDown size={14} />
              </button>
              {showPeople && (
                <>
                  <button className="dismiss" aria-label="Dismiss" onClick={() => setShowPeople(false)} />
                  <div className="popover">
                    {meeting.attendees.map(person => (
                      <button
                        key={person.name}
                        onClick={() => {
                          search('@' + person.name.split(' ')[0])
                          setShowPeople(false)
                        }}
                      >
                        <Avatar name={person.name} />
                        {person.name}
                      </button>
                    ))}
                  </div>
                </>
              )}
            </div>
          )}
          {meeting.tags.map(tag => (
            <button key={tag} className="tag" onClick={() => search('#' + tag)}>
              {tag}
            </button>
          ))}
        </div>
      )}
      {opened === 'loading' && (
        <p className="summary quiet" role="status">
          Unsealing…
        </p>
      )}
      {opened === 'error' && (
        <p className="summary" role="alert">
          Couldn’t open this meeting. Check your connection and try again.
        </p>
      )}
      {typeof opened === 'object' &&
        (transcript ? (
          <section>
            <h2>Transcript</h2>
            {opened.transcript ? (
              parseTranscript(opened.transcript).map((line, index) => (
                <div className="speech" key={index}>
                  <Avatar name={line.speaker} />
                  <div>
                    <b>{line.speaker}</b> <small>{line.time}</small>
                    <p>{line.text}</p>
                  </div>
                </div>
              ))
            ) : (
              <p className="quiet">This meeting has no transcript.</p>
            )}
          </section>
        ) : (
          <div className="notes">
            {opened.notes ? <Markdown source={opened.notes} /> : <p className="summary quiet">This meeting has no notes yet.</p>}
            {opened.myNotes && (
              <section className="my-notes">
                <h2>What you typed</h2>
                <Markdown source={opened.myNotes} />
              </section>
            )}
          </div>
        ))}
    </article>
  )
}

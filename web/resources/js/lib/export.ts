import { fullDate, timeLabel } from './dates'
import type { Meeting } from './vault'

function heading(meeting: Meeting): string {
  const details = [
    meeting.started_at === null ? null : `${fullDate(meeting.started_at)} at ${timeLabel(meeting.started_at)}`,
    meeting.duration_minutes === null ? null : `${meeting.duration_minutes} min`,
  ].filter(Boolean)
  return `# ${meeting.title}\n\n${details.length ? details.join(' · ') + '\n\n' : ''}`
}

/** The notes as one Markdown document, ready to paste into another tool. */
export function notesMarkdown(meeting: Meeting, notes: string): string {
  return heading(meeting) + notes.trim() + '\n'
}

export function transcriptMarkdown(meeting: Meeting, transcript: string): string {
  return heading(meeting) + '## Transcript\n\n' + transcript.trim() + '\n'
}

export function fileName(meeting: Meeting, suffix = ''): string {
  const slug = meeting.title
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
  return `${slug || 'meeting'}${suffix}.md`
}

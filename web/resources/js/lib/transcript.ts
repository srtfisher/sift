export type Line = { speaker: string; time: string; text: string; echo: boolean }

const HEADER = /^\*\*(.+?)\*\*\s+(\d+(?::\d{2}){1,2})(\s+\(may be echo\))?\s*$/

/** Reads the transcript Sift writes: a bold speaker and a time, then what they said. */
export function parseTranscript(markdown: string): Line[] {
  const lines: Line[] = []
  let current: Line | undefined
  for (const raw of markdown.split('\n')) {
    const header = raw.match(HEADER)
    if (header) {
      current = { speaker: header[1], time: header[2], text: '', echo: header[3] !== undefined }
      lines.push(current)
    } else if (current && raw.trim()) {
      current.text += (current.text ? ' ' : '') + raw.trim()
    }
  }
  return lines
}

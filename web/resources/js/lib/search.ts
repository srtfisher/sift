import type { Meeting } from './vault'

/**
 * Whether a meeting matches every word of a query. "@name" looks only at people and
 * "#tag" only at tags; other words look everywhere, including any text already opened.
 */
export function matches(meeting: Meeting, query: string, opened = ''): boolean {
  const people = meeting.attendees.map(person => `${person.name} ${person.email ?? ''}`).join(' ').toLowerCase()
  const tags = meeting.tags.map(tag => tag.toLowerCase())
  const everything = [meeting.title, meeting.snippet ?? '', meeting.app ?? '', meeting.location ?? '', people, tags.join(' '), opened]
    .join(' ')
    .toLowerCase()

  return query
    .toLowerCase()
    .trim()
    .split(/\s+/)
    .filter(Boolean)
    .every(word => {
      if (word.startsWith('@') && word.length > 1) return people.includes(word.slice(1))
      if (word.startsWith('#') && word.length > 1) return tags.some(tag => tag.includes(word.slice(1)))
      return everything.includes(word)
    })
}

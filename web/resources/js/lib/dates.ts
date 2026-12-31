const DAY = 24 * 60 * 60 * 1000

function startOfDay(time: number): number {
  const date = new Date(time)
  date.setHours(0, 0, 0, 0)
  return date.getTime()
}

/** "Today", "Yesterday", or a date, for grouping the list. */
export function dayLabel(time: number | null, now = Date.now()): string {
  if (time === null) return 'Undated'
  const days = Math.round((startOfDay(now) - startOfDay(time)) / DAY)
  if (days === 0) return 'Today'
  if (days === 1) return 'Yesterday'
  return new Date(time).toLocaleDateString('en-US', {
    weekday: 'long',
    month: 'short',
    day: 'numeric',
    year: new Date(time).getFullYear() === new Date(now).getFullYear() ? undefined : 'numeric',
  })
}

export function fullDate(time: number): string {
  return new Date(time).toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric', year: 'numeric' })
}

export function timeLabel(time: number): string {
  return new Date(time).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' })
}

function tone(name: string): number {
  let sum = 0
  for (const char of name) sum = (sum + char.charCodeAt(0)) % 5
  return sum
}

function initials(name: string): string {
  const words = name.trim().split(/\s+/).filter(Boolean)
  return (words.length > 1 ? words[0][0] + words[words.length - 1][0] : name.slice(0, 2)).toUpperCase()
}

export function Avatar({ name }: { name: string }) {
  return (
    <span className={`avatar tone-${tone(name)}`} aria-hidden="true">
      {initials(name)}
    </span>
  )
}

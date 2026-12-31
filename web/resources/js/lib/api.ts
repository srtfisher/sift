export class ApiError extends Error {
  constructor(
    public status: number,
    public body: unknown,
  ) {
    super(`Request failed (${status})`)
  }
}

function xsrf(): string {
  const match = document.cookie.match(/(?:^|; )XSRF-TOKEN=([^;]+)/)
  return match ? decodeURIComponent(match[1]) : ''
}

export async function api<T>(method: string, path: string, body?: unknown, headers: Record<string, string> = {}): Promise<T> {
  const response = await fetch('/api/v1' + path, {
    method,
    credentials: 'same-origin',
    headers: {
      Accept: 'application/json',
      'X-XSRF-TOKEN': xsrf(),
      ...(body === undefined ? {} : { 'Content-Type': 'application/json' }),
      ...headers,
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  })
  const data = response.status === 204 ? undefined : await response.json().catch(() => undefined)
  if (!response.ok) throw new ApiError(response.status, data)
  return data as T
}

export type Account = {
  id: string
  email: string
  has_key: boolean
  generation: number | null
  bytes_used: number
  bytes_limit: number
}

export type SealedMeta = { meeting: string; version: number; generation: number; sealed: string }
export type SealedPart = { version: number; generation: number; sealed: string }
export type Device = { id: number; name: string; last_used_at: string | null; current: boolean }
export type PartName = 'meta' | 'notes' | 'transcript' | 'my-notes'

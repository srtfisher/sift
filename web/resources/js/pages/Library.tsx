import { Head, router, usePage } from '@inertiajs/react'
import { ArrowLeft, Download, Globe2, LockKeyhole, LogOut, PanelLeft, Search, Settings2, Share, ShieldCheck, X } from 'lucide-react'
import { useCallback, useEffect, useRef, useState } from 'react'
import { Avatar } from '../components/Avatar'
import { ExportPanel } from '../components/ExportPanel'
import { Modal } from '../components/Modal'
import { NothingSynced } from '../components/NothingSynced'
import { Reader, type Opened } from '../components/Reader'
import { SharePanel } from '../components/SharePanel'
import { Unlock } from '../components/Unlock'
import { api, type Account } from '../lib/api'
import { dayLabel, timeLabel } from '../lib/dates'
import { fileName, notesMarkdown, transcriptMarkdown } from '../lib/export'
import { forget, remember, remembered } from '../lib/remember'
import { matches } from '../lib/search'
import { loadSeal } from '../lib/seal'
import { listShares, revokeShare, saveShare, type ShareLink } from '../lib/share'
import { Vault, WrongPassphrase, type Meeting } from '../lib/vault'
import type { SharedProps } from '../types'

const mobileLayout = typeof matchMedia === 'undefined' ? null : matchMedia('(max-width: 800px)')

function browseNotes() {
  if (history.state?.note) history.back()
}

export default function Library() {
  const email = usePage<SharedProps>().props.auth.user?.email ?? ''
  const [account, setAccount] = useState<Account>()
  const [vault, setVault] = useState<Vault | null>()
  const [meetings, setMeetings] = useState<Meeting[]>()
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    let active = true
    async function start() {
      try {
        const account = await api<Account>('GET', '/account')
        if (!active) return
        setAccount(account)
        if (!account.has_key) return setVault(null)
        const key = await remembered(account.id)
        setVault(key ? new Vault(account, key, await loadSeal(), api) : null)
      } catch {
        if (active) setFailed(true)
      }
    }
    start()
    return () => {
      active = false
    }
  }, [])

  useEffect(() => {
    if (!vault) return
    let active = true
    vault
      .meetings()
      .then(list => active && setMeetings(list))
      .catch(() => active && setFailed(true))
    return () => {
      active = false
    }
  }, [vault])

  if (failed) {
    return (
      <main className="auth">
        <Head title="Notes" />
        <div className="paper">
          <h2>Couldn’t load your notes</h2>
          <p>Check your connection, then try again.</p>
          <button className="primary wide" onClick={() => location.reload()}>
            Try again
          </button>
        </div>
      </main>
    )
  }
  if (!account || vault === undefined) return <Head title="Notes" />
  if (!account.has_key) {
    return (
      <>
        <Head title="Notes" />
        <NothingSynced email={email} />
      </>
    )
  }
  if (!vault) {
    return (
      <>
        <Head title="Unlock" />
        <Unlock
          email={email}
          unlock={async (passphrase, stay) => {
            try {
              const opened = await Vault.unlock(account, passphrase, await loadSeal(), api)
              if (stay) await remember(account.id, opened.key)
              setVault(opened)
              return true
            } catch (error) {
              if (error instanceof WrongPassphrase) return false
              throw error
            }
          }}
        />
      </>
    )
  }

  return (
    <Workspace
      email={email}
      vault={vault}
      meetings={meetings}
      lock={async () => {
        await forget()
        setMeetings(undefined)
        setVault(null)
      }}
    />
  )
}

function Workspace({ email, vault, meetings, lock }: { email: string; vault: Vault; meetings?: Meeting[]; lock: () => void }) {
  const [query, setQuery] = useState('')
  const [selected, setSelected] = useState<string | null>(history.state?.note ?? null)
  const [transcript, setTranscript] = useState(false)
  const [collapsed, setCollapsed] = useState(false)
  const [mobile, setMobile] = useState(mobileLayout?.matches ?? false)
  const [modal, setModal] = useState<'export' | 'account' | 'share' | null>(null)
  const [filter, setFilter] = useState<'All notes' | 'Shared'>('All notes')
  const [links, setLinks] = useState<Record<string, ShareLink>>({})
  const [opened, setOpened] = useState<Record<string, Opened | 'loading' | 'error'>>({})
  const input = useRef<HTMLInputElement>(null)
  const reader = useRef<HTMLElement>(null)

  useEffect(() => {
    function navigate() {
      setSelected(history.state?.note ?? null)
      setTranscript(false)
      setModal(null)
    }
    function resize() {
      setMobile(mobileLayout?.matches ?? false)
    }
    function onKey(event: KeyboardEvent) {
      if ((event.metaKey || event.ctrlKey) && event.key === 'k') {
        event.preventDefault()
        setCollapsed(false)
        browseNotes()
        requestAnimationFrame(() => input.current?.focus())
      }
    }
    mobileLayout?.addEventListener('change', resize)
    window.addEventListener('popstate', navigate)
    window.addEventListener('keydown', onKey)
    return () => {
      mobileLayout?.removeEventListener('change', resize)
      window.removeEventListener('popstate', navigate)
      window.removeEventListener('keydown', onKey)
    }
  }, [])

  useEffect(() => {
    let active = true
    loadSeal()
      .then(seal => listShares(vault, seal))
      .then(list => active && setLinks(Object.fromEntries(list.map(link => [link.meeting, link]))))
      .catch(() => undefined)
    return () => {
      active = false
    }
  }, [vault])

  const openedText = useCallback(
    (id: string) => {
      const parts = opened[id]
      return typeof parts === 'object' ? [parts.notes, parts.transcript, parts.myNotes].filter(Boolean).join(' ') : ''
    },
    [opened],
  )
  const visible = (meetings ?? []).filter(
    meeting => matches(meeting, query, openedText(meeting.id)) && (filter === 'All notes' || links[meeting.id] !== undefined),
  )
  const current = (meetings ?? []).find(meeting => meeting.id === selected) ?? (mobile ? undefined : visible[0] ?? meetings?.[0])
  const currentId = current?.id

  useEffect(() => {
    if (!currentId || opened[currentId]) return
    setOpened(all => ({ ...all, [currentId]: 'loading' }))
    Promise.all([vault.part(currentId, 'notes'), vault.part(currentId, 'transcript'), vault.part(currentId, 'my-notes')])
      .then(([notes, transcript, myNotes]) => setOpened(all => ({ ...all, [currentId]: { notes, transcript, myNotes } })))
      .catch(() => setOpened(all => ({ ...all, [currentId]: 'error' })))
  }, [currentId, opened, vault])

  useEffect(() => {
    reader.current?.scrollTo(0, 0)
  }, [currentId, transcript])

  function search(value: string) {
    setQuery(value)
    setFilter('All notes')
    setCollapsed(false)
    browseNotes()
  }

  const parts = current ? opened[current.id] : undefined
  const exportable =
    current && typeof parts === 'object'
      ? transcript
        ? parts.transcript && { content: transcriptMarkdown(current, parts.transcript), name: fileName(current, '-transcript') }
        : parts.notes && { content: notesMarkdown(current, parts.notes), name: fileName(current) }
      : null

  return (
    <div className={'workspace' + (collapsed ? ' collapsed' : '') + (!selected ? ' browsing' : '')}>
      <Head title={current && selected ? current.title : 'Notes'} />
      <aside>
        <header>
          <img className="logo" src="/images/sift.svg" alt="Sift" />
          <button className="icon desktop" aria-label="Hide sidebar" onClick={() => setCollapsed(true)}>
            <PanelLeft />
          </button>
        </header>
        <div className="search">
          <Search />
          <input
            ref={input}
            aria-label="Search notes"
            placeholder="Search notes, #tags, @people"
            value={query}
            onChange={event => setQuery(event.target.value)}
          />
          {query ? (
            <button aria-label="Clear search" onClick={() => setQuery('')}>
              <X />
            </button>
          ) : (
            <kbd>⌘K</kbd>
          )}
        </div>
        <nav aria-label="Filter notes">
          {(['All notes', 'Shared'] as const).map(item => (
            <button key={item} aria-pressed={filter === item} onClick={() => setFilter(item)}>
              {item}
            </button>
          ))}
        </nav>
        <div className="list">
          {visible.map((meeting, index) => (
            <div key={meeting.id}>
              {dayLabel(visible[index - 1]?.started_at ?? null) !== dayLabel(meeting.started_at) || index === 0 ? (
                <h3>{dayLabel(meeting.started_at)}</h3>
              ) : null}
              <button
                className="meeting"
                aria-current={!mobile && current?.id === meeting.id}
                onClick={() => {
                  setSelected(meeting.id)
                  setTranscript(false)
                  if (mobile) history.pushState({ note: meeting.id }, '', '#note')
                  else history.replaceState({ note: meeting.id }, '')
                }}
              >
                <span className="dot" data-open={meeting.has_open_items} />
                <span>
                  <strong>{meeting.title}</strong>
                  <small>
                    {[
                      meeting.started_at === null ? null : timeLabel(meeting.started_at),
                      meeting.duration_minutes === null ? null : `${meeting.duration_minutes} min`,
                      meeting.app,
                    ]
                      .filter(Boolean)
                      .join(' · ')}
                  </small>
                </span>
                {links[meeting.id] && <Globe2 aria-label="Shared" />}
              </button>
            </div>
          ))}
          {!meetings && (
            <p className="empty" role="status">
              Unsealing your notes…
            </p>
          )}
          {meetings && !visible.length && (
            <p className="empty">{query ? 'No matching notes.' : filter === 'Shared' ? 'Notes you share will appear here.' : 'Nothing synced yet. New meetings appear here after Sift syncs.'}</p>
          )}
        </div>
        <button className="profile" aria-label="Account" onClick={() => setModal('account')}>
          <Avatar name={email} />
          <span>
            {email}
            <small>
              <ShieldCheck />
              End-to-end encrypted
            </small>
          </span>
          <Settings2 />
        </button>
      </aside>
      <main className="reader">
        <header className="toolbar">
          <div className="tools">
            {collapsed && (
              <button className="icon desktop" aria-label="Show sidebar" onClick={() => setCollapsed(false)}>
                <PanelLeft />
              </button>
            )}
            <button className="icon mobile" aria-label="Browse notes" onClick={browseNotes}>
              <ArrowLeft />
            </button>
            <button className="status desktop" disabled={!current} onClick={() => setModal('share')}>
              {current && links[current.id] ? (
                <>
                  <Globe2 />
                  Shared
                </>
              ) : (
                <>
                  <LockKeyhole />
                  Private
                </>
              )}
            </button>
          </div>
          <div className="tabs">
            <button aria-pressed={!transcript} onClick={() => setTranscript(false)}>
              Notes
            </button>
            <button aria-pressed={transcript} onClick={() => setTranscript(true)}>
              Transcript
            </button>
          </div>
          <div className="tools">
            <button
              className="icon"
              aria-label="Export Markdown"
              title="Export Markdown"
              disabled={!exportable}
              onClick={() => setModal('export')}
            >
              <Download />
            </button>
            <button className="primary share" aria-label="Share note" disabled={!current} onClick={() => setModal('share')}>
              <Share />
              <span>Share</span>
            </button>
          </div>
        </header>
        <section ref={reader} className="scroll">
          {current ? (
            <Reader key={current.id} meeting={current} opened={parts ?? 'loading'} transcript={transcript} search={search} />
          ) : (
            meetings && <p className="empty">Choose a meeting to read it.</p>
          )}
        </section>
      </main>
      {modal === 'export' && exportable && current && (
        <Modal label="Export" close={() => setModal(null)}>
          <h2>Export {transcript ? 'transcript' : 'notes'}</h2>
          <p>
            {transcript
              ? 'The whole transcript, with speaker names.'
              : 'The notes as you see them here. The transcript is not included.'}
          </p>
          <ExportPanel content={exportable.content} name={exportable.name} />
          <small>This is a plain, unencrypted copy. Once it leaves this page, it’s yours to look after.</small>
        </Modal>
      )}
      {modal === 'share' && current && (
        <Modal label="Share" close={() => setModal(null)}>
          <SharePanel
            meeting={current}
            link={links[current.id]}
            ready={typeof parts === 'object' && parts.notes !== null}
            save={async actionItems => {
              if (typeof parts !== 'object' || parts.notes === null) return
              const link = await saveShare(vault, await loadSeal(), current, parts.notes, actionItems, links[current.id])
              setLinks(all => ({ ...all, [current.id]: link }))
            }}
            revoke={async () => {
              await revokeShare(links[current.id].id)
              setLinks(({ [current.id]: _, ...rest }) => rest)
            }}
          />
        </Modal>
      )}
      {modal === 'account' && (
        <Modal label="Account" close={() => setModal(null)}>
          <h2>Your account</h2>
          <p>{email}</p>
          <h3>
            <ShieldCheck />
            End-to-end encrypted
          </h3>
          <p>Your notes were encrypted on your Mac and are opened in this browser. Nobody else can read them, including us.</p>
          <div className="row">
            <button className="text-button" onClick={() => router.post('/logout')}>
              <LogOut />
              Log out
            </button>
            <button className="text-button" onClick={lock}>
              <LockKeyhole />
              Lock now
            </button>
          </div>
        </Modal>
      )}
    </div>
  )
}

import { router } from '@inertiajs/react'
import { Passkeys, UserCancelledError } from '@laravel/passkeys'
import { Fingerprint, Laptop, LockKeyhole, LogOut, ShieldCheck, Trash2, UserRound } from 'lucide-react'
import { useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { api, type Device } from '../lib/api'
import { forget, isRemembered, remember } from '../lib/remember'
import { loadSeal } from '../lib/seal'
import { confirmsDeletion, rewrap } from '../lib/settings'
import { strength } from '../lib/strength'
import type { Vault } from '../lib/vault'

/** A plain name for this device, to tell passkeys apart in the list. */
export function deviceName(userAgent: string): string {
  const known: [RegExp, string][] = [
    [/iPhone/, 'iPhone'],
    [/iPad/, 'iPad'],
    [/Android/, 'Android device'],
    [/Macintosh|Mac OS X/, 'Mac'],
    [/Windows/, 'Windows PC'],
  ]
  return known.find(([pattern]) => pattern.test(userAgent))?.[1] ?? 'This device'
}

export function Settings({ email, vault, lock }: { email: string; vault: Vault; lock: () => void }) {
  const [devices, setDevices] = useState<Device[]>()
  const [stay, setStay] = useState(false)
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [typed, setTyped] = useState('')
  const [tab, setTab] = useState<'account' | 'security' | 'connections' | 'delete'>('account')
  const [draft, setDraft] = useState('')
  const rating = strength(draft)
  const [passkeys, setPasskeys] = useState<{ id: number; name: string; last_used_at: string | null }[]>([])

  const [ai, setAi] = useState<{ enabled: boolean; apps: { client: string; name: string; last_used_at: string | null }[] }>()
  const loadAi = () =>
    api<NonNullable<typeof ai>>('GET', '/ai-apps')
      .then(setAi)
      .catch(() => undefined)

  const loadPasskeys = () =>
    api<{ passkeys: typeof passkeys }>('GET', '/passkeys')
      .then(result => setPasskeys(result.passkeys))
      .catch(() => undefined)

  async function addPasskey() {
    setError('')
    try {
      await Passkeys.register({ name: deviceName(navigator.userAgent) })
      await loadPasskeys()
    } catch (error) {
      if (!(error instanceof UserCancelledError)) setError('Couldn’t add a passkey on this device.')
    }
  }

  async function removePasskey(id: number) {
    await fetch(`/user/passkeys/${id}`, {
      method: 'DELETE',
      headers: { Accept: 'application/json', 'X-XSRF-TOKEN': decodeURIComponent(document.cookie.match(/XSRF-TOKEN=([^;]+)/)?.[1] ?? '') },
    })
    await loadPasskeys()
  }

  useEffect(() => {
    api<{ devices: Device[] }>('GET', '/devices')
      .then(result => setDevices(result.devices))
      .catch(() => setDevices([]))
    isRemembered(vault.account.id).then(setStay)
    loadPasskeys()
    loadAi()
  }, [vault])

  async function changePassphrase(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const form = event.currentTarget
    const fields = new FormData(form)
    const passphrase = String(fields.get('passphrase'))
    setMessage('')
    if (passphrase !== fields.get('confirm')) return setError('The passphrases don’t match.')
    setBusy(true)
    setError('')
    try {
      await api('PUT', '/key', rewrap(await loadSeal(), vault.key, passphrase, vault.account.generation ?? 1))
      form.reset()
      setDraft('')
      setMessage('Passphrase changed. Use the new one on every device from now on.')
    } catch {
      setError('Couldn’t change the passphrase. Nothing was changed.')
    }
    setBusy(false)
  }

  async function deleteEverything() {
    setBusy(true)
    try {
      await api('DELETE', '/account')
      await forget()
      location.href = '/'
    } catch {
      setError('Couldn’t delete the account. Nothing was deleted.')
      setBusy(false)
    }
  }

  const tabs = [
    { id: 'account', label: 'Account', icon: <UserRound /> },
    { id: 'security', label: 'Security', icon: <ShieldCheck /> },
    { id: 'connections', label: 'Connections', icon: <Laptop /> },
    { id: 'delete', label: 'Delete', icon: <Trash2 /> },
  ] as const

  return (
    <div className="settings">
      <nav aria-label="Settings">
        <h2>Settings</h2>
        {tabs.map(item => (
          <button key={item.id} aria-current={tab === item.id ? 'page' : undefined} onClick={() => setTab(item.id)}>
            {item.icon}
            {item.label}
          </button>
        ))}
      </nav>
      <section>
        {tab === 'account' && (
          <>
            <h3>Account</h3>
            <Row label="Signed in as" detail="Sign-in is by email link or passkey. There is no password.">
              <b>{email}</b>
            </Row>
            <Row label="Lock this browser" detail="Closes your notes here until you enter your passphrase again.">
              <button className="quiet" onClick={lock}>
                <LockKeyhole />
                Lock now
              </button>
            </Row>
            <Row label="Log out" detail="Also forgets your passphrase on this device.">
              <button
                className="quiet"
                onClick={async () => {
                  await forget()
                  router.post('/logout')
                }}
              >
                <LogOut />
                Log out
              </button>
            </Row>
          </>
        )}

        {tab === 'security' && (
          <>
            <h3>Security</h3>
            <Row
              label="End-to-end encrypted"
              detail="Your notes were encrypted on your Mac and are opened in this browser. Nobody else can read them, including us."
            >
              <span className="good">
                <ShieldCheck />
                On
              </span>
            </Row>
            <Row label="Stay unlocked on this device" detail="Skips the passphrase here next time. Leave it off on a shared computer.">
              <input
                type="checkbox"
                role="switch"
                aria-label="Stay unlocked on this device"
                checked={stay}
                onChange={async event => {
                  const on = event.target.checked
                  setStay(on)
                  if (on) await remember(vault.account.id, vault.key)
                  else await forget()
                }}
              />
            </Row>

            <h4>Passkeys</h4>
            <p>Sign in with your fingerprint, face or device PIN, without waiting for an email. You still need your passphrase to read your notes.</p>
            {passkeys.map(passkey => (
              <Row
                key={passkey.id}
                label={passkey.name}
                detail={passkey.last_used_at ? 'Last used ' + new Date(passkey.last_used_at).toLocaleString() : 'Not used yet'}
              >
                <button className="quiet danger" onClick={() => removePasskey(passkey.id)}>
                  Remove
                </button>
              </Row>
            ))}
            {Passkeys.isSupported() && (
              <button className="quiet" onClick={addPasskey}>
                <Fingerprint />
                Add a passkey for this device
              </button>
            )}

            <h4>Change passphrase</h4>
            <form onSubmit={changePassphrase}>
              <label>
                New passphrase
                <input
                  type="password"
                  name="passphrase"
                  required
                  minLength={4}
                  placeholder="At least 4 characters. Longer is safer."
                  autoComplete="off"
                  onChange={event => setDraft(event.target.value)}
                />
              </label>
              {rating && (
                <div className="strength" data-level={rating.level} role="status">
                  <span className="bars" aria-hidden="true">
                    <i />
                    <i />
                    <i />
                    <i />
                  </span>
                  <small>{rating.label}</small>
                </div>
              )}
              <label>
                Type it again
                <input type="password" name="confirm" required autoComplete="off" />
              </label>
              <button className="primary" disabled={busy}>
                Change passphrase
              </button>
            </form>
            {message && <p role="status">{message}</p>}
          </>
        )}

        {tab === 'connections' && (
          <>
            <h3>Macs that sync here</h3>
            {devices?.length === 0 && <p>None yet. Turn on sync in Sift on your Mac.</p>}
            {devices?.map(device => (
              <Row
                key={device.id}
                label={device.name}
                detail={device.last_used_at ? 'Last synced ' + new Date(device.last_used_at).toLocaleString() : 'Hasn’t synced yet'}
              >
                <button
                  className="quiet danger"
                  onClick={async () => {
                    await api('DELETE', `/devices/${device.id}`)
                    setDevices(devices.filter(other => other.id !== device.id))
                  }}
                >
                  Sign out
                </button>
              </Row>
            ))}

            {ai?.enabled && (
              <>
                <h4>AI apps</h4>
                <p>
                  {ai.apps.length
                    ? 'While an app is connected, Sift’s server can open your notes to pass them to it. Disconnect an app to end that.'
                    : 'None connected, so nobody but you can read your notes. Add Sift as a connector in Claude or ChatGPT to connect one.'}
                </p>
                {ai.apps.map(app => (
                  <Row
                    key={app.client}
                    label={app.name}
                    detail={app.last_used_at ? 'Last read your notes ' + new Date(app.last_used_at).toLocaleString() : 'Hasn’t read anything yet'}
                  >
                    <button
                      className="quiet danger"
                      onClick={async () => {
                        await api('DELETE', `/ai-apps/${app.client}`)
                        await loadAi()
                      }}
                    >
                      Disconnect
                    </button>
                  </Row>
                ))}
                <Row label="Connector address" detail="Paste this into Claude or ChatGPT when adding a connector.">
                  <code>{location.origin}/mcp</code>
                </Row>
              </>
            )}
          </>
        )}

        {tab === 'delete' && (
          <>
            <h3>Delete everything</h3>
            <p>
              Removes your account, every synced note, your public links and your sign-ins from this server, right away. The notes on your
              Mac are not touched.
            </p>
            <label>
              Type {email} to confirm
              <input type="email" autoComplete="off" value={typed} onChange={event => setTyped(event.target.value)} />
            </label>
            <button className="danger-button" disabled={busy || !confirmsDeletion(email, typed)} onClick={deleteEverything}>
              Delete everything
            </button>
          </>
        )}

        {error && <p role="alert">{error}</p>}
      </section>
    </div>
  )
}

/** One setting: what it is on the left, with a quieter line beneath, and its control on the right. */
function Row({ label, detail, children }: { label: string; detail?: string; children: ReactNode }) {
  return (
    <div className="setting">
      <span>
        {label}
        {detail && <small>{detail}</small>}
      </span>
      {children}
    </div>
  )
}

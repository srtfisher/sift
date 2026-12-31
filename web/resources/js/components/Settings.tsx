import { router } from '@inertiajs/react'
import { Passkeys, UserCancelledError } from '@laravel/passkeys'
import { Fingerprint, KeyRound, Laptop, LockKeyhole, LogOut, ShieldCheck, Trash2 } from 'lucide-react'
import { useEffect, useState, type FormEvent } from 'react'
import { api, type Device } from '../lib/api'
import { forget, isRemembered, remember } from '../lib/remember'
import { loadSeal } from '../lib/seal'
import { confirmsDeletion, rewrap } from '../lib/settings'
import { strength } from '../lib/strength'
import type { Vault } from '../lib/vault'

export function Settings({ email, vault, lock }: { email: string; vault: Vault; lock: () => void }) {
  const [devices, setDevices] = useState<Device[]>()
  const [stay, setStay] = useState(false)
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [typed, setTyped] = useState('')
  const [draft, setDraft] = useState('')
  const rating = strength(draft)
  const [passkeys, setPasskeys] = useState<{ id: number; name: string; last_used_at: string | null }[]>([])

  const loadPasskeys = () =>
    api<{ passkeys: typeof passkeys }>('GET', '/passkeys')
      .then(result => setPasskeys(result.passkeys))
      .catch(() => undefined)

  async function addPasskey() {
    setError('')
    try {
      await Passkeys.register({ name: navigator.platform || 'This device' })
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

  return (
    <>
      <h2>Your account</h2>
      <p>{email}</p>

      <h3>
        <ShieldCheck />
        End-to-end encrypted
      </h3>
      <p>Your notes were encrypted on your Mac and are opened in this browser. Nobody else can read them, including us.</p>
      <label className="option plain">
        <LockKeyhole />
        Stay unlocked on this device
        <input
          type="checkbox"
          role="switch"
          checked={stay}
          onChange={async event => {
            const on = event.target.checked
            setStay(on)
            if (on) await remember(vault.account.id, vault.key)
            else await forget()
          }}
        />
      </label>

      <h3>
        <KeyRound />
        Change passphrase
      </h3>
      <form onSubmit={changePassphrase}>
        <label>
          New passphrase
          <input type="password" name="passphrase" required minLength={4}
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
        <button className="primary wide" disabled={busy}>
          Change passphrase
        </button>
      </form>
      {message && <p role="status">{message}</p>}

      <h3>
        <Fingerprint />
        Passkeys
      </h3>
      <p>Sign in with your fingerprint, face or device PIN, without waiting for an email. You still need your passphrase to read your notes.</p>
      {passkeys.map(passkey => (
        <div className="row device" key={passkey.id}>
          <span>
            {passkey.name}
            <small>{passkey.last_used_at ? 'Last used ' + new Date(passkey.last_used_at).toLocaleString() : 'Not used yet'}</small>
          </span>
          <button className="danger" onClick={() => removePasskey(passkey.id)}>
            Remove
          </button>
        </div>
      ))}
      {Passkeys.isSupported() && (
        <button className="secondary wide" onClick={addPasskey}>
          Add a passkey for this device
        </button>
      )}

      <h3>
        <Laptop />
        Macs that sync here
      </h3>
      {devices?.length === 0 && <p>None yet.</p>}
      {devices?.map(device => (
        <div className="row device" key={device.id}>
          <span>
            {device.name}
            <small>{device.last_used_at ? 'Last synced ' + new Date(device.last_used_at).toLocaleString() : 'Hasn’t synced yet'}</small>
          </span>
          <button
            className="danger"
            onClick={async () => {
              await api('DELETE', `/devices/${device.id}`)
              setDevices(devices.filter(other => other.id !== device.id))
            }}
          >
            Sign out
          </button>
        </div>
      ))}

      <h3>
        <Trash2 />
        Delete everything
      </h3>
      <p>
        Removes your account, every synced note, your public links and your sign-ins from this server, right away. The notes on your Mac are
        not touched.
      </p>
      <label>
        Type {email} to confirm
        <input type="email" autoComplete="off" value={typed} onChange={event => setTyped(event.target.value)} />
      </label>
      <button className="danger-button wide" disabled={busy || !confirmsDeletion(email, typed)} onClick={deleteEverything}>
        Delete everything
      </button>
      {error && <p role="alert">{error}</p>}

      <div className="row">
        <button
          className="text-button"
          onClick={async () => {
            await forget()
            router.post('/logout')
          }}
        >
          <LogOut />
          Log out
        </button>
        <button className="text-button" onClick={lock}>
          <LockKeyhole />
          Lock now
        </button>
      </div>
    </>
  )
}

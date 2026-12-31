import { ArrowRight } from 'lucide-react'
import { useState, type FormEvent } from 'react'
import { Strays } from './SmallTalk'

export function Unlock({ email, unlock }: { email: string; unlock: (passphrase: string, stay: boolean) => Promise<boolean> }) {
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const fields = new FormData(event.currentTarget)
    setBusy(true)
    setError('')
    try {
      if (!(await unlock(String(fields.get('passphrase')), fields.get('stay') === 'on'))) {
        setError('Couldn’t unlock your notes. Check your passphrase and try again.')
      }
    } catch {
      setError('Couldn’t reach the server. Check your connection and try again.')
    }
    setBusy(false)
  }

  return (
    <main className="auth">
      <div className="pitch">
        <img className="logo" src="/images/sift.svg" alt="Sift" />
        <h1>Your notes are locked.</h1>
        <p>They were encrypted on your Mac. Your passphrase opens them here, in this browser. It’s never sent to us.</p>
        <Strays />
      </div>
      <form className="paper" onSubmit={submit}>
        <h2>Unlock notes</h2>
        <p>{email}</p>
        <label>
          Passphrase
          <input required autoFocus autoComplete="off" type="password" name="passphrase" />
        </label>
        <label className="check-row">
          <input type="checkbox" name="stay" />
          Stay unlocked on this device
        </label>
        {error && <p role="alert">{error}</p>}
        <button className="primary wide" disabled={busy}>
          {busy ? 'Unlocking…' : 'Unlock'} <ArrowRight />
        </button>
        <small>Forgot it? Nobody can reset it for you, but Sift on your Mac can set a new one in Settings.</small>
      </form>
    </main>
  )
}

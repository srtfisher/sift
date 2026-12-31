import { Head } from '@inertiajs/react'
import { ArrowRight, Bot, TriangleAlert } from 'lucide-react'
import { useRef, useState, type FormEvent } from 'react'
import { Strays } from '../components/SmallTalk'
import { api, type Account } from '../lib/api'
import { fromBase64, toBase64 } from '../lib/bytes'
import { loadSeal } from '../lib/seal'
import { Vault, WrongPassphrase } from '../lib/vault'

type Props = {
  client: { id: string; name: string }
  authToken: string
  state: string | null
  serverKey: string | null
  csrf: string
}

/**
 * Where an account lets an AI app read its notes. Approving asks for the passphrase,
 * because it hands this server a sealed copy of the account's key for that one app.
 */
export default function ApproveAiApp({ client, authToken, state, serverKey, csrf }: Props) {
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const approve = useRef<HTMLFormElement>(null)

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!serverKey) return
    const passphrase = String(new FormData(event.currentTarget).get('passphrase'))
    setBusy(true)
    setError('')
    try {
      const account = await api<Account>('GET', '/account')
      if (!account.has_key) {
        setError('Turn on sync in Sift on your Mac first. There’s nothing here for an app to read yet.')
        return setBusy(false)
      }
      const seal = await loadSeal()
      const vault = await Vault.unlock(account, passphrase, seal, api)
      await api('PUT', `/ai-apps/${client.id}`, { sealed_key: toBase64(seal.sealForServer(fromBase64(serverKey), vault.key)) })
      approve.current?.submit()
    } catch (error) {
      setError(
        error instanceof WrongPassphrase
          ? 'That passphrase isn’t right. Check it and try again.'
          : 'Couldn’t connect the app. Check your connection and try again.',
      )
      setBusy(false)
    }
  }

  return (
    <main className="auth">
      <Head title={`Connect ${client.name}`} />
      <div className="pitch">
        <img className="logo" src="/images/sift.svg" alt="Sift" />
        <h1>Let {client.name} read your notes?</h1>
        <p>It will be able to search and read your synced notes and transcripts when you ask it about them. It can’t change them.</p>
        <Strays />
      </div>
      <div className="paper">
        <h2>
          <Bot /> Connect {client.name}
        </h2>
        {serverKey ? (
          <form onSubmit={submit}>
            <p className="caution">
              <TriangleAlert />
              <span>
                This is the one exception to “only you can read them.” While {client.name} is connected, Sift’s server can open your
                notes to pass them along, and {client.name} will see what it reads. You can disconnect it at any time.
              </span>
            </p>
            <label>
              Your passphrase
              <input required autoFocus autoComplete="off" type="password" name="passphrase" />
            </label>
            {error && <p role="alert">{error}</p>}
            <button className="primary wide" disabled={busy}>
              {busy ? 'Connecting…' : `Connect ${client.name}`} <ArrowRight />
            </button>
          </form>
        ) : (
          <p role="alert">This server doesn’t allow AI apps to be connected.</p>
        )}
        <form method="post" action="/oauth/authorize" className="center">
          <input type="hidden" name="_token" value={csrf} />
          <input type="hidden" name="_method" value="DELETE" />
          <input type="hidden" name="state" value={state ?? ''} />
          <input type="hidden" name="client_id" value={client.id} />
          <input type="hidden" name="auth_token" value={authToken} />
          <button className="text-button">Don’t connect</button>
        </form>
        <form ref={approve} method="post" action="/oauth/authorize" hidden>
          <input type="hidden" name="_token" value={csrf} />
          <input type="hidden" name="state" value={state ?? ''} />
          <input type="hidden" name="client_id" value={client.id} />
          <input type="hidden" name="auth_token" value={authToken} />
        </form>
      </div>
    </main>
  )
}

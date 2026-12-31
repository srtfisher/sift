import { Head, useForm, usePage } from '@inertiajs/react'
import { Passkeys, UserCancelledError } from '@laravel/passkeys'
import { ArrowRight, ArrowUpRight, Fingerprint, MailCheck } from 'lucide-react'
import { useEffect, useState, type FormEvent } from 'react'
import { SmallTalk, Strays } from '../components/SmallTalk'
import type { SharedProps } from '../types'

export default function Entry({ marketing, needsToken }: { marketing: boolean; needsToken: boolean }) {
  const { status } = usePage<SharedProps>().props
  const form = useForm({ email: '', access_token: '' })
  const sent = status === 'link-sent'
  const [canUsePasskey, setCanUsePasskey] = useState(false)
  const [passkeyError, setPasskeyError] = useState('')

  useEffect(() => setCanUsePasskey(Passkeys.isSupported()), [])

  async function usePasskey() {
    setPasskeyError('')
    try {
      const { redirect } = await Passkeys.verify()
      location.href = redirect ?? '/notes'
    } catch (error) {
      if (!(error instanceof UserCancelledError)) setPasskeyError('That passkey didn’t work here. Use an email link instead.')
    }
  }

  function submit(event: FormEvent) {
    event.preventDefault()
    form.post('/login')
  }

  return (
    <main className="auth entry">
      <Head title="Sign in" />
      <SmallTalk />
      <div className="pitch">
        <a href={marketing ? '/' : '/login'}>
          <img className="logo" src="/images/sift.svg" alt="Sift" />
        </a>
        <h1>
          Your notes.
          <br />
          Only yours.
        </h1>
        <p>
          Sift works on your Mac without an account. Turn on sync if you want your notes here too. They’re encrypted on your Mac first, so
          nobody else can read them. Not even us.
        </p>
        {marketing ? (
          <a className="learn" href="/">
            Learn more about Sift <ArrowRight />
          </a>
        ) : (
          <a className="learn" href="https://siftnotes.xyz/" target="_blank" rel="noopener">
            Learn more about Sift <ArrowUpRight />
          </a>
        )}
        <Strays label="you’re on mute" />
      </div>
      {sent ? (
        <div className="paper" role="status">
          <h2>
            <MailCheck /> Check your email
          </h2>
          <p>If that address can sign in, a link is on its way. It works once and expires in 15 minutes.</p>
          <p className="center">
            <a href="/login">Use a different address</a>
          </p>
        </div>
      ) : (
        <form className="paper" onSubmit={submit}>
          <h2>Sign in</h2>
          <p>We’ll email you a link. There’s no password to remember.</p>
          <label>
            Email
            <input
              type="email"
              name="email"
              required
              autoComplete="email"
              placeholder="you@example.com"
              value={form.data.email}
              onChange={event => form.setData('email', event.target.value)}
            />
          </label>
          {form.errors.email && <p role="alert">{form.errors.email}</p>}
          {needsToken && (
            <label>
              Access token
              <input
                type="password"
                name="access_token"
                autoComplete="off"
                placeholder="Only for a new account"
                value={form.data.access_token}
                onChange={event => form.setData('access_token', event.target.value)}
              />
            </label>
          )}
          {form.errors.access_token && <p role="alert">{form.errors.access_token}</p>}
          <button className="primary wide" disabled={form.processing}>
            Email me a link <ArrowRight />
          </button>
          {canUsePasskey && (
            <button type="button" className="secondary wide" onClick={usePasskey}>
              <Fingerprint /> Sign in with a passkey
            </button>
          )}
          {passkeyError && <p role="alert">{passkeyError}</p>}
          <small>
            {needsToken
              ? 'New here? This server asks for its access token before it creates an account. '
              : 'New here? The same link creates your account. '}
            Sync itself is turned on from Sift on your Mac.
          </small>
        </form>
      )}
    </main>
  )
}

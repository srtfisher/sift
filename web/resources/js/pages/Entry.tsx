import { Head, useForm, usePage } from '@inertiajs/react'
import { ArrowRight, ArrowUpRight, MailCheck } from 'lucide-react'
import type { FormEvent } from 'react'
import { SmallTalk, Strays } from '../components/SmallTalk'
import type { SharedProps } from '../types'

export default function Entry() {
  const { status } = usePage<SharedProps>().props
  const form = useForm({ email: '' })
  const sent = status === 'link-sent'

  function submit(event: FormEvent) {
    event.preventDefault()
    form.post('/login', { preserveState: false })
  }

  return (
    <main className="auth entry">
      <Head title="Sign in" />
      <SmallTalk />
      <div className="pitch">
        <img className="logo" src="/brand/sift.svg" alt="Sift" />
        <h1>
          Your notes.
          <br />
          Only yours.
        </h1>
        <p>
          Sift works on your Mac without an account. Turn on sync if you want your notes here too. They’re encrypted on your Mac first, so
          nobody else can read them. Not even us.
        </p>
        <a className="learn" href="https://siftnotes.xyz/" target="_blank" rel="noopener">
          Learn more about Sift <ArrowUpRight />
        </a>
        <Strays label="you’re on mute" />
      </div>
      {sent ? (
        <div className="paper" role="status">
          <h2>
            <MailCheck /> Check your email
          </h2>
          <p>If that address can sign in, a link is on its way. It works once and expires in 15 minutes.</p>
          <p className="center">
            <a href="/">Use a different address</a>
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
          <button className="primary wide" disabled={form.processing}>
            Email me a link <ArrowRight />
          </button>
          <small>New here? The same link creates your account. Sync itself is turned on from Sift on your Mac.</small>
        </form>
      )}
    </main>
  )
}

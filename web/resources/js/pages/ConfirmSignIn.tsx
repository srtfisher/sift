import { Head, router } from '@inertiajs/react'
import { ArrowRight } from 'lucide-react'
import { useState } from 'react'
import { Strays } from '../components/SmallTalk'

export default function ConfirmSignIn({ token, valid }: { token: string; valid: boolean }) {
  const [busy, setBusy] = useState(false)

  return (
    <main className="auth">
      <Head title="Sign in" />
      <div className="pitch">
        <img className="logo" src="/images/sift.svg" alt="Sift" />
        <h1>{valid ? 'Almost there.' : 'That link has expired.'}</h1>
        <p>{valid ? 'One more tap, so we know it’s you and not your mail app.' : 'Sign-in links work once and last 15 minutes.'}</p>
        <Strays />
      </div>
      <div className="paper">
        {valid ? (
          <>
            <h2>Sign in to Sift</h2>
            <button
              className="primary wide"
              disabled={busy}
              onClick={() => {
                setBusy(true)
                router.post(`/login/${token}`, {}, { onFinish: () => setBusy(false) })
              }}
            >
              Continue <ArrowRight />
            </button>
          </>
        ) : (
          <>
            <h2>Ask for a new link</h2>
            <a className="primary wide" href="/login">
              Back to sign in
            </a>
          </>
        )}
      </div>
    </main>
  )
}

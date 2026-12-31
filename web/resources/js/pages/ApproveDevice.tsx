import { Head, router, usePage } from '@inertiajs/react'
import { ArrowRight, Laptop } from 'lucide-react'
import { useState } from 'react'
import { Strays } from '../components/SmallTalk'
import type { SharedProps } from '../types'

export default function ApproveDevice({ name, challenge }: { name: string; challenge: string }) {
  const { auth } = usePage<SharedProps>().props
  const [busy, setBusy] = useState(false)

  return (
    <main className="auth">
      <Head title="Connect a Mac" />
      <div className="pitch">
        <img className="logo" src="/images/sift.svg" alt="Sift" />
        <h1>Connect this Mac?</h1>
        <p>Only approve this if you just chose “Turn on sync” in Sift on your own Mac.</p>
        <Strays />
      </div>
      <div className="paper">
        <h2>
          <Laptop /> {name}
        </h2>
        <p>
          It will be able to send notes to <b>{auth.user?.email}</b>. They’re encrypted before they leave the Mac, and you’ll choose the
          passphrase there.
        </p>
        <button
          className="primary wide"
          disabled={busy}
          onClick={() => {
            setBusy(true)
            router.post('/devices/connect', { name, challenge }, { onFinish: () => setBusy(false) })
          }}
        >
          Connect <ArrowRight />
        </button>
        <p className="center">
          <a href="/notes">Not now</a>
        </p>
      </div>
    </main>
  )
}

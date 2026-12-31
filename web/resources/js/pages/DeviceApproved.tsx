import { Head } from '@inertiajs/react'
import { ArrowRight } from 'lucide-react'
import { useEffect } from 'react'
import { Strays } from '../components/SmallTalk'

export default function DeviceApproved({ url }: { url: string }) {
  useEffect(() => {
    window.location.href = url
  }, [url])

  return (
    <main className="auth">
      <Head title="Back to Sift" />
      <div className="pitch">
        <img className="logo" src="/images/sift.svg" alt="Sift" />
        <h1>Back to Sift.</h1>
        <p>Your Mac is connected. Sift will ask for a passphrase next. It never leaves your Mac.</p>
        <Strays />
      </div>
      <div className="paper">
        <h2>Nothing happened?</h2>
        <a className="primary wide" href={url}>
          Open Sift <ArrowRight />
        </a>
      </div>
    </main>
  )
}

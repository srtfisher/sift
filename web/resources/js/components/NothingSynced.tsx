import { router } from '@inertiajs/react'
import { LogOut } from 'lucide-react'
import { Strays } from './SmallTalk'

export function NothingSynced({ email }: { email: string }) {
  return (
    <main className="auth">
      <div className="pitch">
        <img className="logo" src="/images/sift.svg" alt="Sift" />
        <h1>Nothing here yet.</h1>
        <p>That’s how it should be. Your notes stay on your Mac until you decide to sync them.</p>
        <Strays />
      </div>
      <div className="paper">
        <h2>Turn on sync from your Mac</h2>
        <ol className="steps">
          <li>Open Sift and go to Settings.</li>
          <li>Under Sync, choose “Turn on sync” and sign in as {email}.</li>
          <li>Pick a passphrase. Your Mac encrypts your notes with it before they leave.</li>
        </ol>
        <small>We can’t read what you sync, and we can’t reset your passphrase. Keep it somewhere safe.</small>
        <button className="text-button" onClick={() => router.post('/logout')}>
          <LogOut />
          Log out
        </button>
      </div>
    </main>
  )
}

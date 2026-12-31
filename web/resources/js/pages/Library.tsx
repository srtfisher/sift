import { Head, router, usePage } from '@inertiajs/react'
import type { SharedProps } from '../types'

export default function Library() {
  const { auth } = usePage<SharedProps>().props

  return (
    <main className="auth">
      <Head title="Notes" />
      <div className="paper">
        <h2>You’re signed in</h2>
        <p>{auth.user?.email}</p>
        <button className="primary wide" onClick={() => router.post('/logout')}>
          Log out
        </button>
      </div>
    </main>
  )
}

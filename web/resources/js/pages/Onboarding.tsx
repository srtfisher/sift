import { Head, router } from '@inertiajs/react'
import { ArrowLeft, ArrowRight, Check, CornerLeftDown, KeyRound, Laptop, Link2, Trash2 } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { Strays } from '../components/SmallTalk'
import { samples } from '../lib/sample'

const steps = [
  ['Welcome to Sift.', 'Sift turns calls into decisions and action items. Here’s a made-up team getting ready to launch a website.'],
  ['Sync is up to you.', 'Sift works on your Mac without it. If you turn it on, your notes show up here too.'],
  ['Only you can read them.', 'A passphrase you choose encrypts your notes on your Mac before anything is sent.'],
]

export default function Onboarding() {
  const [step, setStep] = useState(0)
  const [checked, setChecked] = useState(false)
  const [busy, setBusy] = useState(false)
  const heading = useRef<HTMLHeadingElement>(null)
  const sample = samples()[0]

  useEffect(() => {
    heading.current?.focus({ preventScroll: true })
    window.scrollTo(0, 0)
  }, [step])

  return (
    <main className="auth onboarding">
      <Head title="Welcome" />
      <div className="pitch">
        <img className="logo" src="/images/sift.svg" alt="Sift" />
        <h1 ref={heading} tabIndex={-1}>
          {steps[step][0]}
        </h1>
        <p>{steps[step][1]}</p>
        <Strays />
      </div>
      <div className="paper">
        <header>
          <span>
            Step {step + 1} of {steps.length}
          </span>
          <progress value={step + 1} max={steps.length} aria-label="Progress" />
        </header>
        {step === 0 && (
          <>
            <h2>Try a sample meeting</h2>
            <div className="sample-meeting">
              <h3>{sample.meta.title}</h3>
              <p>{sample.meta.snippet}</p>
              <div className="hint" role="status">
                {checked ? (
                  <span>
                    <Check />
                    Checked off! Tap again to undo.
                  </span>
                ) : (
                  <>
                    <CornerLeftDown aria-hidden="true" />
                    <span>Try checking off this task</span>
                  </>
                )}
              </div>
              <button className="task" role="checkbox" aria-checked={checked} onClick={() => setChecked(!checked)}>
                <span className="circle">{checked && <Check size={14} strokeWidth={3} />}</span>
                <span>Send the revised budget to Priya</span>
              </button>
            </div>
            <small>This one is only a sample. On the web your real notes are for reading; you check things off in Sift on your Mac.</small>
          </>
        )}
        {step === 1 && (
          <>
            <h2>You turn sync on from your Mac</h2>
            <div className="choice static">
              <Laptop />
              <span>
                In Sift, open Settings and choose “Turn on sync”
                <small>Until you do, nothing leaves your Mac and this library stays empty. The audio never leaves it at all.</small>
              </span>
            </div>
            <a className="secondary wide" href="sift://settings">
              Open Sift on this Mac
            </a>
            <div className="choice static">
              <Trash2 />
              <span>
                Change your mind anytime
                <small>Turn sync off in Sift, or delete everything here. The notes on your Mac are never touched.</small>
              </span>
            </div>
          </>
        )}
        {step === 2 && (
          <>
            <h2>Your passphrase, your notes</h2>
            <div className="choice static">
              <KeyRound />
              <span>
                We never see your passphrase
                <small>So we can’t read your notes, and we can’t reset it. A Mac that’s already signed in can set a new one.</small>
              </span>
            </div>
            <div className="choice static">
              <Link2 />
              <span>
                Sharing is a separate copy
                <small>A public link shows only the sections you pick. Anyone who has the link can read that copy, so it isn’t encrypted like the rest.</small>
              </span>
            </div>
          </>
        )}
        {step < steps.length - 1 ? (
          <button className="primary wide" onClick={() => setStep(step + 1)}>
            Continue <ArrowRight />
          </button>
        ) : (
          <button
            className="primary wide"
            disabled={busy}
            onClick={() => {
              setBusy(true)
              router.post('/welcome', {}, { onFinish: () => setBusy(false) })
            }}
          >
            Open my library <ArrowRight />
          </button>
        )}
        {step > 0 && (
          <button className="text-button" disabled={busy} onClick={() => setStep(step - 1)}>
            <ArrowLeft />
            Back
          </button>
        )}
      </div>
    </main>
  )
}

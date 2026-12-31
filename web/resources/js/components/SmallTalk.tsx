export function SmallTalk() {
  return (
    <div className="small-talk" aria-hidden="true">
      <span>you’re on mute</span>
      <span>hmm</span>
      <span>can you see my screen?</span>
      <span>no, you go</span>
      <span>bye, bye</span>
      <span>one sec</span>
      <i />
      <i />
      <i />
      <i />
      <i />
      <i />
      <i />
      <i />
      <i />
      <i />
    </div>
  )
}

export function Strays({ label }: { label?: string }) {
  return (
    <div className="strays" aria-hidden="true">
      <i />
      <i />
      <i />
      <i />
      {label && <span>{label}</span>}
    </div>
  )
}

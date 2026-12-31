import { Check, Copy, Download } from 'lucide-react'
import { useEffect, useMemo, useState } from 'react'

export function ExportPanel({ content, name }: { content: string; name: string }) {
  const [copied, setCopied] = useState(false)
  const [manual, setManual] = useState(false)
  const url = useMemo(() => URL.createObjectURL(new Blob([content], { type: 'text/markdown;charset=utf-8' })), [content])
  useEffect(() => () => URL.revokeObjectURL(url), [url])

  async function copy() {
    try {
      await navigator.clipboard.writeText(content)
      setCopied(true)
      setTimeout(() => setCopied(false), 2000)
    } catch {
      setManual(true)
    }
  }

  return (
    <div className="export">
      <button onClick={copy}>
        {copied ? <Check /> : <Copy />}
        {copied ? 'Copied' : 'Copy Markdown'}
      </button>
      <a download={name} href={url}>
        <Download />
        Download .md
      </a>
      {manual && <textarea aria-label="Markdown" readOnly onFocus={event => event.target.select()} value={content} />}
    </div>
  )
}

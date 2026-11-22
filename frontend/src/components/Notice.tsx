import { useEffect, useState } from 'react'
import { Modal } from './Modal'

// In-app replacement for window.alert: notify() from anywhere, <NoticeHost/> (mounted once in AppShell) shows it
// in the accessible Modal. Multi-line text keeps its line breaks (install logs).
type Notice = { title: string; text: string; tone: 'info' | 'error' }
let show: ((n: Notice) => void) | null = null

export function notify(text: string, title = 'IMPHC', tone: Notice['tone'] = 'info') {
  if (show) show({ title, text, tone })
  else console.warn(title + ': ' + text) // shortcut: before the shell mounts there is nowhere to show it
}
export const notifyError = (e: unknown, title = 'Error') => notify(e instanceof Error ? e.message : String(e), title, 'error')

export function NoticeHost() {
  const [n, setN] = useState<Notice | null>(null)
  useEffect(() => {
    show = setN
    return () => {
      show = null
    }
  }, [])
  if (!n) return null
  return (
    <Modal title={n.title} onClose={() => setN(null)}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
        <p role={n.tone === 'error' ? 'alert' : undefined} className={n.text.includes('\n') ? 'mono' : undefined}
          style={{ margin: 0, whiteSpace: 'pre-wrap', fontSize: 13, color: n.tone === 'error' ? 'var(--danger)' : 'var(--text)', maxHeight: '50vh', overflow: 'auto' }}>
          {n.text}
        </p>
        <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
          <button className="btn btn-primary" onClick={() => setN(null)}>
            OK
          </button>
        </div>
      </div>
    </Modal>
  )
}

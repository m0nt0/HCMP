import { useEffect, useRef, useState, type ReactNode } from 'react'
import { InfoIcon } from '../components/icons'
import { Modal } from '../components/Modal'
import { StatusPill } from '../components/ui'
import { errText, isYes } from './pageUtil'

/// Small helpers shared by the wave B3 pages (shared components themselves are owned by wave A).

export function ErrorBox({ text }: { text: string | null | undefined }) {
  if (!text) return null
  return (
    <div className="callout" role="alert" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
      <InfoIcon />
      <span style={{ minWidth: 0, overflowWrap: 'anywhere' }}>{text}</span>
    </div>
  )
}

export const Loading = () => (
  <div className="card" role="status" style={{ padding: 18 }}>
    <span className="dim">Loading…</span>
  </div>
)

export function YesNo({ value, yes = 'Yes', no = 'No' }: { value: unknown; yes?: string; no?: string }) {
  const y = isYes(value)
  return <StatusPill tone={y ? 'success' : 'neutral'}>{y ? yes : no}</StatusPill>
}

/// Label tied to its control via `id` (pass the same id to the input/select/textarea child).
export function Field({ label, id, children, grow }: { label: ReactNode; id: string; children: ReactNode; grow?: boolean }) {
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 5, flex: grow ? '1 1 200px' : undefined, minWidth: 0 }}>
      <label htmlFor={id} style={{ fontSize: 13, fontWeight: 500, color: 'var(--text-dim)' }}>
        {label}
      </label>
      {children}
    </div>
  )
}

export function Tabs<T extends string>({ value, onChange, items }: { value: T; onChange: (v: T) => void; items: [T, string][] }) {
  return (
    <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }} role="group" aria-label="View">
      {items.map(([k, label]) => (
        <button key={k} className={value === k ? 'btn btn-primary' : 'btn'} aria-pressed={value === k} onClick={() => onChange(k)}>
          {label}
        </button>
      ))}
    </div>
  )
}

export interface Ask {
  title: string
  /// What will happen / the consequence.
  body: ReactNode
  label: string
  run: () => Promise<unknown>
}

/// Confirmation dialog for dangerous actions: states the consequence, shows the API error inline.
export function Confirm({ ask, onClose }: { ask: Ask; onClose: () => void }) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const cancel = useRef<HTMLButtonElement>(null)
  useEffect(() => cancel.current?.focus(), [])
  const go = async () => {
    setBusy(true)
    setError(null)
    try {
      await ask.run()
      onClose()
    } catch (e) {
      setError(errText(e))
      setBusy(false)
    }
  }
  return (
    <Modal title={ask.title} onClose={onClose}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
        <div style={{ fontSize: 15 }}>{ask.body}</div>
        <ErrorBox text={error} />
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button ref={cancel} className="btn" onClick={onClose}>
            Cancel
          </button>
          <button className="btn btn-danger" disabled={busy} onClick={go}>
            {busy ? 'Working…' : ask.label}
          </button>
        </div>
      </div>
    </Modal>
  )
}

export const H2 = ({ children }: { children: ReactNode }) => <h2 style={{ fontSize: 18, margin: '8px 0 0' }}>{children}</h2>

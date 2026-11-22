import { useState, type ReactNode } from 'react'
import { Modal } from './Modal'

/// Consequence-first confirmation. With `typeToConfirm` the button stays disabled until that exact text is typed
/// (used for the most destructive mirror actions). The caller runs the API call in `onConfirm`.
export function ConfirmDialog({
  title,
  consequence,
  confirmLabel,
  typeToConfirm,
  busy,
  disabled,
  disabledTitle,
  error,
  tone = 'danger',
  onConfirm,
  onClose,
  children,
}: {
  title: string
  consequence: ReactNode
  confirmLabel: string
  typeToConfirm?: string
  busy?: boolean
  disabled?: boolean
  disabledTitle?: string
  error?: ReactNode
  tone?: 'danger' | 'primary'
  onConfirm: () => void
  onClose: () => void
  children?: ReactNode
}) {
  const [typed, setTyped] = useState('')
  const ok = !typeToConfirm || typed === typeToConfirm
  return (
    <Modal title={title} onClose={onClose}>
      <form
        style={{ display: 'flex', flexDirection: 'column', gap: 14 }}
        onSubmit={(e) => {
          e.preventDefault()
          if (ok && !busy && !disabled) onConfirm()
        }}
      >
        {error && (
          <div role="alert" className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)', borderColor: 'var(--danger)' }}>
            {error}
          </div>
        )}
        <div style={{ fontSize: 14, lineHeight: 1.5 }}>{consequence}</div>
        {children}
        {typeToConfirm && (
          <label style={{ display: 'flex', flexDirection: 'column', gap: 6, fontSize: 13, color: 'var(--text-dim)' }}>
            <span>
              Type <b className="mono" style={{ color: 'var(--text)' }}>{typeToConfirm}</b> to confirm
            </span>
            <input
              className="mono"
              value={typed}
              autoComplete="off"
              spellCheck={false}
              onChange={(e) => setTyped(e.target.value)}
              style={{ fontSize: 14, background: 'var(--bg)', border: '1px solid var(--border-strong)', borderRadius: 8, padding: '8px 10px', color: 'var(--text)' }}
            />
          </label>
        )}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, flexWrap: 'wrap' }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" className={tone === 'danger' ? 'btn btn-danger' : 'btn btn-primary'} disabled={!ok || busy || disabled} title={disabledTitle}>
            {busy ? 'Working…' : confirmLabel}
          </button>
        </div>
      </form>
    </Modal>
  )
}

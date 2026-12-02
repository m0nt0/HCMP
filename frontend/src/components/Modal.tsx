import { useEffect, useId, useRef, type KeyboardEvent, type ReactNode } from 'react'
import { useNarrow } from '../lib/useNarrow'

const FOCUSABLE = 'a[href],button:not(:disabled),input:not(:disabled),select:not(:disabled),textarea:not(:disabled),[tabindex]:not([tabindex="-1"])'

/// Accessible dialog: Escape closes, Tab is trapped inside, focus returns to the opener, aria-modal + labelledby,
/// full-screen under 900px. Initial focus goes to the first field/button in the body (not the close button).
// wide: for content that needs room (message bodies, HL7 segments, trees); narrow dialogs stay 440 px
export function Modal({ title, onClose, children, wide }: { title: string; onClose: () => void; children: ReactNode; wide?: boolean }) {
  const titleId = useId()
  const narrow = useNarrow()
  const box = useRef<HTMLDivElement>(null)
  const body = useRef<HTMLDivElement>(null)

  useEffect(() => {
    const opener = document.activeElement as HTMLElement | null
    // a combobox (RefInput) opens its suggestion list on focus: not for the initial focus, the dialog box takes it instead
    const first = body.current?.querySelector<HTMLElement>(FOCUSABLE)
    ;(first?.getAttribute('role') === 'combobox' ? box.current : (first ?? box.current))?.focus()
    return () => opener?.focus?.()
  }, [])

  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key === 'Escape') {
      e.stopPropagation()
      onClose()
    } else if (e.key === 'Tab') {
      const items = [...(box.current?.querySelectorAll<HTMLElement>(FOCUSABLE) ?? [])]
      if (items.length === 0) return e.preventDefault()
      const first = items[0]
      const last = items[items.length - 1]
      if (e.shiftKey && (document.activeElement === first || document.activeElement === box.current)) {
        e.preventDefault()
        last.focus()
      } else if (!e.shiftKey && document.activeElement === last) {
        e.preventDefault()
        first.focus()
      }
    }
  }

  return (
    <div
      style={{
        position: 'fixed',
        inset: 0,
        background: 'rgba(20,20,19,0.45)',
        display: 'flex',
        alignItems: narrow ? 'stretch' : 'center',
        justifyContent: 'center',
        zIndex: 100,
      }}
      onMouseDown={(e) => e.target === e.currentTarget && onClose()}
    >
      <div
        ref={box}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        onKeyDown={onKeyDown}
        className="card"
        style={
          narrow
            ? { width: '100%', height: '100%', overflow: 'auto', padding: 16, borderRadius: 0, border: 0 }
            : { width: wide ? 'min(960px, calc(100vw - 32px))' : 'min(440px, calc(100vw - 32px))', maxHeight: '85vh', overflow: 'auto', padding: 24, boxShadow: '0 12px 32px rgba(20,20,19,0.18)' }
        }
      >
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 16 }}>
          <h2 id={titleId} style={{ fontSize: 17 }}>{title}</h2>
          <button type="button" onClick={onClose} className="iconbtn" aria-label="Close" style={{ border: 'none' }}>
            ×
          </button>
        </div>
        <div ref={body}>{children}</div>
      </div>
    </div>
  )
}

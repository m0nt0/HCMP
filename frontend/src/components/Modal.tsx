import type { ReactNode } from 'react'

export function Modal({ title, onClose, children }: { title: string; onClose: () => void; children: ReactNode }) {
  return (
    <div
      style={{
        position: 'fixed',
        inset: 0,
        background: 'rgba(20,20,19,0.45)',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        zIndex: 100,
      }}
      onClick={onClose}
    >
      <div
        className="card"
        style={{ width: 'min(440px, calc(100vw - 32px))', maxHeight: '85vh', overflow: 'auto', padding: 24, boxShadow: '0 12px 32px rgba(20,20,19,0.18)' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 16 }}>
          <h2 style={{ fontSize: 17 }}>{title}</h2>
          <button onClick={onClose} className="iconbtn" aria-label="Close" style={{ border: 'none' }}>
            ×
          </button>
        </div>
        {children}
      </div>
    </div>
  )
}

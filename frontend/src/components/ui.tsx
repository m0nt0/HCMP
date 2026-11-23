import { useEffect, useRef, useState, type KeyboardEvent, type MouseEvent as ReactMouseEvent, type ReactNode, type RefObject } from 'react'
import { relativeTime } from '../lib/relativeTime'

/// Small shared presentational pieces (redesign wave A). Every page should use these instead of
/// hand-rolled badges/headers so the look stays in one place (styles: styles/tokens.css).

/// Page title block: breadcrumb, serif title, optional description and a right-aligned action (e.g. the primary button).
export function PageHeader({
  breadcrumb,
  title,
  description,
  actions,
}: {
  breadcrumb?: string
  title: string
  description?: ReactNode
  actions?: ReactNode
}) {
  return (
    <div className="page-head">
      <div>
        {breadcrumb && <div className="page-crumb">{breadcrumb}</div>}
        <h1 className="page-title">{title}</h1>
        {description && <p className="page-desc">{description}</p>}
      </div>
      {actions}
    </div>
  )
}

export type Tone = 'success' | 'warning' | 'danger' | 'neutral'

/// Dot + word; colour comes from the tokens and is never the only signal (the word is always there).
export function StatusPill({ tone, children, pill = false }: { tone: Tone; children: ReactNode; pill?: boolean }) {
  return (
    <span className={`status status-${tone}${pill ? ' status-pill' : ''}`}>
      <span className="dot" aria-hidden="true" />
      {children}
    </span>
  )
}

/// First `max` items as chips, then "+K" (full list in the tooltip). Accepts an array or a comma-separated string.
export function ChipList({ items, max = 2, empty = 'None' }: { items: string[] | string | null | undefined; max?: number; empty?: string }) {
  const list = (Array.isArray(items) ? items : String(items ?? '').split(',')).map((s) => s.trim()).filter(Boolean)
  if (list.length === 0) return <span className="dim">{empty}</span>
  return (
    <span className="chips" title={list.join(', ')}>
      {list.slice(0, max).map((s) => (
        <span key={s} className="chip mono">
          {s}
        </span>
      ))}
      {list.length > max && <span className="chip chip-more">+{list.length - max}</span>}
    </span>
  )
}

export const SystemTag = () => <span className="tag-system">system</span>

/// "3 min ago" / "never", exact value in the tooltip.
export function RelTime({ value }: { value: unknown }) {
  const exact = String(value ?? '')
  return (
    <span className="dim" title={exact || 'never'}>
      {relativeTime(exact)}
    </span>
  )
}

/// ⋯ button + menu. Children are plain <button>s (styled by .rowmenu button; add className="menu-danger" for
/// Delete); clicking any of them closes the menu. Keyboard: Enter/Space opens, arrows/Home/End move, Esc closes.
/// trigger: render your own opener (rail tile, top-bar chip) instead of the ⋯ button; side 'right' opens beside it.
/// Right-click / the Menu key (contextmenu) also opens it.
export type MenuTrigger = (p: {
  ref: RefObject<HTMLButtonElement | null>
  toggle: () => void
  onContextMenu: (e: ReactMouseEvent) => void
  'aria-haspopup': 'menu'
  'aria-expanded': boolean
}) => ReactNode
export function RowMenu({ label, children, trigger: renderTrigger, side }: { label: string; children: ReactNode; trigger?: MenuTrigger; side?: 'right' }) {
  const [pos, setPos] = useState<{ top?: number; bottom?: number; right?: number; left?: number } | null>(null)
  const trigger = useRef<HTMLButtonElement>(null)
  const menu = useRef<HTMLDivElement>(null)
  const close = (refocus = false) => {
    setPos(null)
    if (refocus) trigger.current?.focus()
  }

  useEffect(() => {
    if (!pos) return
    menu.current?.querySelector<HTMLButtonElement>('button:not(:disabled)')?.focus()
    const away = (e: Event) => {
      if (!menu.current?.contains(e.target as Node) && !trigger.current?.contains(e.target as Node)) setPos(null)
    }
    const shut = () => setPos(null)
    document.addEventListener('mousedown', away)
    window.addEventListener('scroll', shut, true)
    window.addEventListener('resize', shut)
    return () => {
      document.removeEventListener('mousedown', away)
      window.removeEventListener('scroll', shut, true)
      window.removeEventListener('resize', shut)
    }
  }, [pos])

  const open = () => {
    const r = trigger.current!.getBoundingClientRect()
    if (side === 'right') return setPos({ top: Math.min(r.top, window.innerHeight - 280), left: r.right + 6 })
    const below = window.innerHeight - r.bottom > 200
    setPos({ ...(below ? { top: r.bottom + 4 } : { bottom: window.innerHeight - r.top + 4 }), right: window.innerWidth - r.right })
  }

  const onKeyDown = (e: KeyboardEvent) => {
    const items = [...(menu.current?.querySelectorAll<HTMLButtonElement>('button:not(:disabled)') ?? [])]
    const i = items.indexOf(document.activeElement as HTMLButtonElement)
    const go = (n: number) => {
      e.preventDefault()
      items[(n + items.length) % items.length]?.focus()
    }
    if (e.key === 'ArrowDown') go(i + 1)
    else if (e.key === 'ArrowUp') go(i - 1)
    else if (e.key === 'Home') go(0)
    else if (e.key === 'End') go(-1)
    else if (e.key === 'Escape') {
      e.preventDefault()
      close(true)
    } else if (e.key === 'Tab') close()
  }

  const toggle = () => (pos ? close() : open())
  const onContextMenu = (e: ReactMouseEvent) => {
    e.preventDefault()
    open()
  }
  return (
    <>
      {renderTrigger ? renderTrigger({ ref: trigger, toggle, onContextMenu, 'aria-haspopup': 'menu', 'aria-expanded': pos !== null }) : (
      <button
        ref={trigger}
        type="button"
        className="iconbtn"
        aria-label={label}
        aria-haspopup="menu"
        aria-expanded={pos !== null}
        onClick={() => (pos ? close() : open())}
      >
        <svg className="icon" width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
          <circle cx="5" cy="12" r="1.8" />
          <circle cx="12" cy="12" r="1.8" />
          <circle cx="19" cy="12" r="1.8" />
        </svg>
      </button>
      )}
      {pos && (
        <div
          ref={menu}
          className="rowmenu"
          role="menu"
          style={pos}
          onKeyDown={onKeyDown}
          onClick={(e) => (e.target as HTMLElement).closest('button') && close()}
        >
          {children}
        </div>
      )}
    </>
  )
}

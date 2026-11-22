import { useEffect, useMemo, useRef, useState, type KeyboardEvent, type RefObject } from 'react'
import { useNavigate } from 'react-router-dom'
import { apiFetch } from '../lib/apiClient'
import { useLicense } from '../lib/license'
import { isEnabled, type FeatureName } from '../lib/licenseGate'
import { useMirrorStatus } from '../lib/useMirrorStatus'
import { useTheme } from '../lib/theme'
import { instanceLabel, useTarget } from '../lib/target'
import { LicenseBadge } from './LicenseBadge'
import { MenuIcon, MoonIcon, SearchIcon, SunIcon } from './icons'
import { groups } from './Sidebar'

interface HealthInfo {
  instanceName: string
  systemMode: string
}

interface SearchEntry {
  label: string
  to: string
  group: string
  requires?: FeatureName
}

/// Flattened once from Sidebar's own `groups` — one source of truth for "what pages exist" instead
/// of a second hand-maintained list. Entries with no route (not built yet) aren't searchable.
const searchIndex: SearchEntry[] = [
  { label: 'Home', to: '/', group: '' },
  ...groups.flatMap((g) => g.leaves.filter((leaf) => leaf.to).map((leaf) => ({ label: leaf.label, to: leaf.to as string, group: g.label, requires: leaf.requires }))),
]

/// System Mode badge color follows the real portal's own convention: Live is the one you can break
/// production with, so it gets the alarming color; Test is a step down; Development (or unset) is
/// neutral. Set from Configuration → Memory and Startup (Config.Startup:SystemMode).
function systemModeBadgeClass(mode: string): string {
  const normalized = mode.toLowerCase()
  if (normalized === 'live') return 'badge badge-danger'
  if (normalized === 'test') return 'badge badge-accent'
  return 'badge'
}

/// Mirror role -> dot colour: healthy roles green, down/disconnected red, anything else (waiting, transition...) amber.
function roleDot(role: string): string {
  const r = role.toLowerCase()
  if (/primary|backup|async|connected/.test(r) && !/not|dis/.test(r)) return 'var(--success)'
  if (/down|stopped|not|dis/.test(r)) return 'var(--danger)'
  return 'var(--warning)'
}

const isMac = /Mac|iPhone|iPad/.test(navigator.platform)

export function TopBar({ menuRef, drawerOpen, onMenu }: { menuRef: RefObject<HTMLButtonElement | null>; drawerOpen: boolean; onMenu: () => void }) {
  const mirror = useMirrorStatus()
  const { selected } = useTarget()
  const { theme, toggle } = useTheme()
  const navigate = useNavigate()
  const license = useLicense()
  const [health, setHealth] = useState<HealthInfo | null>(null)
  const [query, setQuery] = useState('')
  const [open, setOpen] = useState(false)
  const [searchOpen, setSearchOpen] = useState(false) // phone only: the search field is revealed by the 🔍 button
  const [activeIndex, setActiveIndex] = useState(0)
  const inputRef = useRef<HTMLInputElement>(null)

  useEffect(() => {
    const onKey = (e: globalThis.KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault()
        setSearchOpen(true)
        inputRef.current?.focus()
      }
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [])

  useEffect(() => {
    apiFetch<HealthInfo>('/health')
      .then(setHealth)
      .catch(() => setHealth(null))
  }, [])

  const matches = useMemo(() => {
    const q = query.trim().toLowerCase()
    if (!q) return []
    return searchIndex
      .filter((e) => isEnabled(license, e.requires)) // unlicensed pages are not offered
      .filter((e) => e.label.toLowerCase().includes(q) || e.group.toLowerCase().includes(q))
      .slice(0, 8)
  }, [query, license])

  const go = (entry: SearchEntry) => {
    navigate(entry.to)
    setQuery('')
    setOpen(false)
    setSearchOpen(false)
    inputRef.current?.blur()
  }

  const onKeyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (!open || matches.length === 0) return
    if (e.key === 'ArrowDown') {
      e.preventDefault()
      setActiveIndex((i) => (i + 1) % matches.length)
    } else if (e.key === 'ArrowUp') {
      e.preventDefault()
      setActiveIndex((i) => (i - 1 + matches.length) % matches.length)
    } else if (e.key === 'Enter') {
      e.preventDefault()
      go(matches[activeIndex])
    } else if (e.key === 'Escape') {
      setOpen(false)
      inputRef.current?.blur()
    }
  }

  return (
    <header className="topbar">
      <button ref={menuRef} className="iconbtn menu-btn" onClick={onMenu} aria-label="Open menu" aria-expanded={drawerOpen}>
        <MenuIcon />
      </button>
      <span className="topbar-brand">HCMP</span>
      <label className={`topbar-search${searchOpen ? ' open' : ''}`}>
        <span className="sr-only">Jump to a page, class, or setting</span>
        <SearchIcon />
        <input
          ref={inputRef}
          placeholder="Jump to a page, class or setting"
          value={query}
          onChange={(e) => {
            setQuery(e.target.value)
            setActiveIndex(0)
            setOpen(true)
          }}
          onFocus={() => setOpen(true)}
          onBlur={() => setTimeout(() => (setOpen(false), setSearchOpen(false)), 120)}
          onKeyDown={onKeyDown}
        />
        <kbd aria-hidden="true">{isMac ? '⌘K' : 'Ctrl+K'}</kbd>
        {open && matches.length > 0 && (
          <div
            className="card"
            role="listbox"
            style={{
              position: 'absolute',
              top: 'calc(100% + 4px)',
              left: 0,
              right: 0,
              padding: 4,
              zIndex: 50,
              boxShadow: '0 12px 32px rgba(20,20,19,0.28)',
            }}
          >
            {matches.map((entry, i) => (
              <div
                key={entry.to}
                role="option"
                aria-selected={i === activeIndex}
                onMouseDown={() => go(entry)}
                onMouseEnter={() => setActiveIndex(i)}
                style={{
                  padding: '8px 10px',
                  borderRadius: 6,
                  cursor: 'pointer',
                  fontSize: 14,
                  background: i === activeIndex ? 'var(--accent-soft)' : 'transparent',
                  color: i === activeIndex ? 'var(--accent-text)' : 'var(--text)',
                  display: 'flex',
                  justifyContent: 'space-between',
                  gap: 10,
                }}
              >
                <span>{entry.label}</span>
                {entry.group && <span style={{ fontSize: 12, color: 'var(--text-faint)' }}>{entry.group}</span>}
              </div>
            ))}
          </div>
        )}
      </label>
      <div className="topbar-spacer" />
      <div className="topbar-right">
        {selected && (
          <span className="pill target-pill" title={`All calls go to ${selected.hostname}:${selected.webServerPort}`}>
            Managing {instanceLabel(selected)}
          </span>
        )}
        {health && (
          <span className="pill" title={mirror.status === 'ready' && mirror.data.isMember ? `Mirror ${mirror.data.mirrorName}` : 'Not a mirror member'}>
            <span
              className="dot"
              aria-hidden="true"
              style={{ background: mirror.status === 'ready' && mirror.data.isMember ? roleDot(mirror.data.role) : 'var(--text-faint)' }}
            />
            <span className="mono" style={{ fontSize: 13 }}>
              {mirror.status === 'ready' && mirror.data.isMember && mirror.data.memberName ? mirror.data.memberName : health.instanceName}
            </span>
            {mirror.status === 'ready' && mirror.data.isMember && <span>· {mirror.data.role}</span>}
          </span>
        )}
        {health?.systemMode && <span className={systemModeBadgeClass(health.systemMode)}>{health.systemMode.toUpperCase()}</span>}
        <LicenseBadge className="topbar-license" />
        <button className="iconbtn search-btn" aria-label="Search" onClick={() => { setSearchOpen(true); setTimeout(() => inputRef.current?.focus(), 0) }}>
          <SearchIcon width={20} height={20} />
        </button>
        <button
          className="iconbtn"
          onClick={toggle}
          aria-label={theme === 'dark' ? 'Switch to light theme' : 'Switch to dark theme'}
        >
          {theme === 'dark' ? <SunIcon /> : <MoonIcon />}
        </button>
      </div>
    </header>
  )
}

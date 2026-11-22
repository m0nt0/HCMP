import { useEffect, useMemo, useRef, useState, type KeyboardEvent } from 'react'
import { useNavigate } from 'react-router-dom'
import { apiFetch } from '../lib/apiClient'
import { useLicense } from '../lib/license'
import { daysToExpiry, EXPIRY_WARN_DAYS, isEnabled, type FeatureName } from '../lib/licenseGate'
import { useMirrorStatus } from '../lib/useMirrorStatus'
import { useTheme } from '../lib/theme'
import { MoonIcon, SearchIcon, SunIcon } from './icons'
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

export function TopBar() {
  const mirror = useMirrorStatus()
  const { theme, toggle } = useTheme()
  const navigate = useNavigate()
  const license = useLicense()
  const days = daysToExpiry(license)
  const expiring = days !== null && days <= EXPIRY_WARN_DAYS
  const [health, setHealth] = useState<HealthInfo | null>(null)
  const [query, setQuery] = useState('')
  const [open, setOpen] = useState(false)
  const [activeIndex, setActiveIndex] = useState(0)
  const inputRef = useRef<HTMLInputElement>(null)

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
    <div className="topbar">
      <label className="topbar-search" style={{ justifySelf: 'start' }}>
        <span className="sr-only">Jump to a page, class, or setting</span>
        <SearchIcon />
        <input
          ref={inputRef}
          placeholder="Jump to a page, class, or setting…"
          value={query}
          onChange={(e) => {
            setQuery(e.target.value)
            setActiveIndex(0)
            setOpen(true)
          }}
          onFocus={() => setOpen(true)}
          onBlur={() => setTimeout(() => setOpen(false), 120)}
          onKeyDown={onKeyDown}
        />
        {open && matches.length > 0 && (
          <div
            className="card"
            style={{
              position: 'absolute',
              top: 'calc(100% + 4px)',
              left: 0,
              width: 320,
              padding: 4,
              zIndex: 50,
              boxShadow: '0 12px 32px rgba(20,20,19,0.18)',
            }}
          >
            {matches.map((entry, i) => (
              <div
                key={entry.to}
                onMouseDown={() => go(entry)}
                onMouseEnter={() => setActiveIndex(i)}
                style={{
                  padding: '8px 10px',
                  borderRadius: 6,
                  cursor: 'pointer',
                  fontSize: 13,
                  background: i === activeIndex ? 'var(--accent-soft)' : 'transparent',
                  color: i === activeIndex ? 'var(--accent-text)' : 'var(--text)',
                  display: 'flex',
                  justifyContent: 'space-between',
                  gap: 10,
                }}
              >
                <span>{entry.label}</span>
                {entry.group && <span style={{ fontSize: 11, color: 'var(--text-faint)' }}>{entry.group}</span>}
              </div>
            ))}
          </div>
        )}
      </label>
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 2, justifySelf: 'center' }}>
        {health && (
          <>
            <span className="mono" style={{ fontSize: 12.5, color: 'var(--text-dim)', lineHeight: 1 }}>
              {health.instanceName}
            </span>
            {health.systemMode && (
              <span className={systemModeBadgeClass(health.systemMode)} style={{ padding: '1px 8px', fontSize: 9.5 }}>
                <span className="dot" style={{ width: 4, height: 4 }} />
                {health.systemMode.toUpperCase()}
              </span>
            )}
          </>
        )}
      </div>
      <div className="topbar-right" style={{ justifySelf: 'end' }}>
        {license && (
          <span className={`badge${expiring || !license.valid ? ' badge-danger' : ''}`} title={license.capacity}>
            {license.community ? 'Community' : license.product}
            {license.expirationDate && ` · scade ${license.expirationDate}`}
            {!license.valid ? ' · licenza non valida' : days !== null && days < 0 ? ' · scaduta' : expiring ? ` · scade tra ${days} gg` : ''}
          </span>
        )}
        {mirror.status === 'ready' && mirror.data.isMember && (
          <span className="badge badge-accent">
            <span className="dot" />
            {mirror.data.role.toUpperCase()}
          </span>
        )}
        {mirror.status === 'ready' && !mirror.data.isMember && (
          <span className="badge">
            <span className="dot" />
            Not a mirror member
          </span>
        )}
        <button className="iconbtn" onClick={toggle} aria-label="Toggle dark mode">
          {theme === 'dark' ? <SunIcon /> : <MoonIcon />}
        </button>
      </div>
    </div>
  )
}

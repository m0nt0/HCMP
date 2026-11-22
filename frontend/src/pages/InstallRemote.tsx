import { useState } from 'react'
import { InfoIcon } from '../components/icons'
import { PageHeader, StatusPill } from '../components/ui'
import { apiFetch } from '../lib/apiClient'

// M5 self-install (doc/plan.md §15.11): probe another IRIS node and push IMPHC onto it through its
// Atelier REST API. The password only lives in this component's state and is sent per request.
interface Info {
  atelier: number
  installed: number
  version: string
  instance: string
  iris: string
}

const input = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
} as const

export function InstallRemotePage() {
  const [f, setF] = useState({ baseUrl: '', user: '', password: '' })
  const [info, setInfo] = useState<Info | null>(null)
  const [log, setLog] = useState<string[]>([])
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  const call = (path: '/install/probe' | '/install/remote') =>
    apiFetch<{ info?: Info; log?: string[] }>(path, { method: 'POST', body: JSON.stringify(f) })

  const run = async (install: boolean) => {
    setBusy(true)
    setError(null)
    try {
      if (install) setLog((await call('/install/remote')).log ?? [])
      setInfo((await call('/install/probe')).info ?? null)
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setBusy(false)
    }
  }

  const field = (k: keyof typeof f, label: string, type = 'text', placeholder = '') => (
    <label style={{ display: 'flex', flexDirection: 'column', gap: 5, fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' }}>
      {label}
      <input style={input} type={type} autoComplete={type === 'password' ? 'new-password' : 'off'} placeholder={placeholder} value={f[k]} onChange={(e) => setF({ ...f, [k]: e.target.value })} />
    </label>
  )
  const ready = f.baseUrl && f.user && f.password && !busy
  const uploaded = log.filter((l) => l.startsWith('Uploaded ')).length

  return (
    <>
      <PageHeader
        breadcrumb="Mirror / Install"
        title="Install IMPHC on a node"
        description="Push IMPHC onto another IRIS instance (for example a new mirror member). Probe first to see what is there, then install."
      />
      <div className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 14, maxWidth: 560 }}>
        <div className="callout">
          <InfoIcon />
          <span>
            Uses the target's Atelier REST API (/api/atelier). The account needs %Developer and %Admin_Secure on the target. If Atelier is
            disabled there, install IMPHC manually.
          </span>
        </div>
        {field('baseUrl', 'Node web address', 'text', 'http://host:52773')}
        {field('user', 'User')}
        {field('password', 'Password', 'password')}
        <div style={{ display: 'flex', gap: 8 }}>
          <button className="btn" disabled={!ready} onClick={() => run(false)}>
            Probe
          </button>
          <button className="btn btn-primary" disabled={!ready} onClick={() => run(true)}>
            {busy ? 'Working…' : info?.installed ? 'Upgrade IMPHC' : 'Install IMPHC'}
          </button>
        </div>
        {error && (
          <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
            <InfoIcon />
            <span>{error}</span>
          </div>
        )}
        {info && (
          <div style={{ fontSize: 13, display: 'flex', flexDirection: 'column', gap: 8 }}>
            <span>{info.iris}</span>
            <span style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
              <StatusPill pill tone={info.atelier ? 'success' : 'danger'}>Atelier {info.atelier ? 'available' : 'not available'}</StatusPill>
              <StatusPill pill tone={info.installed ? 'success' : 'neutral'}>IMPHC {info.installed ? `installed (v${info.version})` : 'not installed'}</StatusPill>
            </span>
          </div>
        )}
        {log.length > 0 && (
          <pre style={{ margin: 0, fontSize: 12, maxHeight: 260, overflow: 'auto', background: 'var(--bg)', padding: 10, borderRadius: 8 }}>
            {log.filter((l) => !l.startsWith('Uploaded ')).join('\n')}
            {`\n(${uploaded} classes uploaded)`}
          </pre>
        )}
      </div>
    </>
  )
}

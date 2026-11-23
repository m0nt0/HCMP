import { useState, type FormEvent } from 'react'
import { apiFetch } from '../lib/apiClient'
import { useTarget } from '../lib/target'
import { InfoIcon } from './icons'
import { Modal } from './Modal'
import { RefInput } from './RefInput'

const input = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
} as const
const label = { display: 'flex', flexDirection: 'column', gap: 5, fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' } as const

interface NodeResult {
  id: string
  ok?: boolean
  installed?: boolean
  state?: string
  error?: string
  log?: string[]
}

/// Register an instance (always in THIS instance's registry, no stored credentials), test it through the user's own identity,
/// and when HCMP is missing there offer the existing remote install (Atelier), which needs an administrator login once.
export function AddInstance({ onClose }: { onClose: () => void }) {
  const { reload, select } = useTarget()
  const [v, setV] = useState({ displayName: '', hostname: '', webServerPort: '52773', useHttps: false, sslConfig: '' })
  const [node, setNode] = useState<NodeResult | null>(null)
  const [admin, setAdmin] = useState({ username: '', password: '' })
  const [log, setLog] = useState<string[]>([])
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  const callout = (tone: 'danger' | 'warning' | 'success', text: string) => (
    <div className="callout" role={tone === 'danger' ? 'alert' : 'status'} style={{ background: `var(--${tone}-soft)`, color: tone === 'warning' ? 'var(--text)' : `var(--${tone})` }}>
      <InfoIcon />
      <span>{text}</span>
    </div>
  )
  const run = async (fn: () => Promise<void>) => {
    setBusy(true)
    setError(null)
    try {
      await fn()
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
    }
    setBusy(false)
  }
  const test = async (id: string) => {
    const r = await apiFetch<NodeResult>(`/nodes/${id}/test`, { method: 'POST' }, true)
    setNode({ ...r, id })
    reload()
  }

  const add = (e: FormEvent) =>
    void (e.preventDefault(), run(async () => {
      const body = { ...v, webServerPort: Number(v.webServerPort), hostname: v.hostname.trim() }
      const created = node ?? (await apiFetch<NodeResult>('/nodes', { method: 'POST', body: JSON.stringify(body) }, true))
      await test(created.id)
    }))

  const install = (e: FormEvent) =>
    void (e.preventDefault(), run(async () => {
      if (!node) return
      // the administrator login is used for this one install and forgotten again: the proxy never needs a stored account
      await apiFetch(`/nodes/${node.id}`, { method: 'PUT', body: JSON.stringify(admin) }, true)
      try {
        const r = await apiFetch<NodeResult>(`/nodes/${node.id}/install`, { method: 'POST' }, true)
        setLog(r.log ?? [])
      } finally {
        await apiFetch(`/nodes/${node.id}`, { method: 'PUT', body: JSON.stringify({ username: '', password: '' }) }, true)
      }
      setAdmin({ username: '', password: '' })
      await test(node.id)
    }))

  const ready = node?.ok
  const needsInstall = node && !node.ok && node.state === 'NeedsInstall'
  return (
    <Modal title="Add an instance" onClose={onClose}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
        <span style={{ fontSize: 12, color: 'var(--text-dim)' }}>
          HCMP calls this instance as the user you are logged in as: the same username and password must exist there, and HCMP must be installed on it.
        </span>
        {error && callout('danger', error)}
        {!v.useHttps && callout('warning', 'Plain http: your password is sent in clear text to this instance on every call. Use https unless this network is trusted.')}
        <form onSubmit={add} style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <label style={label}>
            Display name (optional)
            <input style={input} value={v.displayName} maxLength={64} placeholder="e.g. Prod 2" disabled={!!node} onChange={(e) => setV({ ...v, displayName: e.target.value })} />
          </label>
          <label style={label}>
            Host (Web Gateway)
            <input style={input} value={v.hostname} required autoComplete="off" disabled={!!node} onChange={(e) => setV({ ...v, hostname: e.target.value })} />
          </label>
          <label style={label}>
            Port
            <input style={input} value={v.webServerPort} required inputMode="numeric" pattern="[0-9]+" disabled={!!node} onChange={(e) => setV({ ...v, webServerPort: e.target.value })} />
          </label>
          <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 13 }}>
            <input type="checkbox" checked={v.useHttps} disabled={!!node} onChange={(e) => setV({ ...v, useHttps: e.target.checked })} />
            Use https
          </label>
          {v.useHttps && (
            <label style={label}>
              SSL/TLS configuration (client, on this instance)
              <RefInput kind="sslConfig" local value={v.sslConfig} disabled={!!node} onChange={(s) => setV({ ...v, sslConfig: s })} />
            </label>
          )}
          {ready && callout('success', 'Connected. Select the instance in the rail to manage it.')}
          {node && !ready && !needsInstall && callout('danger', node.error || 'Could not reach HCMP on this instance. Check host, port and https settings.')}
          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
            <button type="button" className="btn" onClick={onClose}>
              {ready ? 'Close' : 'Cancel'}
            </button>
            {ready ? (
              <button type="button" className="btn btn-primary" onClick={() => select(node.id)}>
                Manage it now
              </button>
            ) : (
              <button type="submit" className="btn btn-primary" disabled={busy}>
                {busy ? 'Working…' : node ? 'Test again' : 'Add and test'}
              </button>
            )}
          </div>
        </form>
        {needsInstall && (
          <form onSubmit={install} style={{ display: 'flex', flexDirection: 'column', gap: 12, borderTop: '1px solid var(--border)', paddingTop: 12 }}>
            {callout('warning', 'The gateway answers but HCMP is not installed on that instance. Install it now through its Atelier API: enter an administrator login for it (used once, not stored).')}
            <label style={label}>
              Administrator username
              <input style={input} value={admin.username} required autoComplete="off" onChange={(e) => setAdmin({ ...admin, username: e.target.value })} />
            </label>
            <label style={label}>
              Administrator password
              <input style={input} type="password" value={admin.password} required autoComplete="new-password" onChange={(e) => setAdmin({ ...admin, password: e.target.value })} />
            </label>
            <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
              <button type="submit" className="btn btn-primary" disabled={busy}>
                {busy ? 'Installing…' : 'Install HCMP there'}
              </button>
            </div>
          </form>
        )}
        {log.length > 0 && (
          <pre className="mono" style={{ margin: 0, fontSize: 12, maxHeight: 160, overflow: 'auto', whiteSpace: 'pre-wrap' }}>
            {log.join('\n')}
          </pre>
        )}
      </div>
    </Modal>
  )
}

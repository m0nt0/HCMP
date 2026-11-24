import { useState, type FormEvent } from 'react'
import { apiFetch, headersFor } from '../lib/apiClient'

export interface InstallResult {
  ok: boolean
  error?: string
  needsAdmin?: boolean
  log?: string[]
  node?: { ok?: boolean; state?: string; error?: string }
}

/// Installs HCMP on registered instance `id` through its Atelier API. Without `admin` the login HCMP already uses for that
/// instance goes (the per-instance login if set, else the user's own); with it, an administrator login used for this call only.
export const installOn = (id: string, admin?: { username: string; password: string }) =>
  apiFetch<InstallResult>(`/nodes/${id}/install`, { method: 'POST', body: admin ? JSON.stringify(admin) : undefined, headers: headersFor(id) }, true)

export const input = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '8px 10px',
  color: 'var(--text)',
} as const
export const label = { display: 'flex', flexDirection: 'column', gap: 5, fontSize: 12, fontWeight: 500, color: 'var(--text-dim)' } as const

/// Administrator login for one install (never stored). onSubmit does the work; the form clears the password afterwards.
export function AdminLoginForm({ busy, onSubmit }: { busy: boolean; onSubmit: (admin: { username: string; password: string }) => void }) {
  const [admin, setAdmin] = useState({ username: '', password: '' })
  const submit = (e: FormEvent) => {
    e.preventDefault()
    onSubmit(admin)
    setAdmin({ username: '', password: '' })
  }
  return (
    <form onSubmit={submit} style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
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
  )
}

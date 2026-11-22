import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface CSPSession {
  id: string
  username: string
  preserve: string
  application: string
  timeout: string
  licenseId: string
  sesProcessId: string
  allowEndSession: string
}

/// System Operations → Web Sessions. Backed by %CSP.Session:SessionInfo, same query the real
/// portal's page uses (doc/plan.md M9); End Session calls the same $$DeleteSession^%SYS.cspServer
/// entry point the real portal's button does.
export function CSPSessionsPage() {
  const lockOperate = useLock('IMPHC_Operate')
  const [rows, setRows] = useState<CSPSession[] | null>(null)
  const [error, setError] = useState<string | null>(null)

  const load = () => {
    apiFetch<CSPSession[]>('/csp-sessions')
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])

  const end = async (row: CSPSession) => {
    if (!confirm(`End session for "${row.username || 'unauthenticated'}"?`)) return
    try {
      await apiFetch(`/csp-sessions/${encodeURIComponent(row.id)}`, { method: 'DELETE' })
      load()
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Operations / Web Sessions</div>
      <h1 style={{ fontSize: 24, marginBottom: 16 }}>Web Sessions</h1>

      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {!rows && !error && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
          Loading…
        </div>
      )}
      {rows && (
        <DataTable
          columns={[
            { key: 'id', label: 'Session ID', mono: true },
            { key: 'username', label: 'Username' },
            { key: 'application', label: 'Application' },
            { key: 'timeout', label: 'Timeout' },
            { key: 'sesProcessId', label: 'Process' },
          ]}
          rows={rows}
          rowKey={(r) => r.id}
          renderActions={(row) => (
            <button
              className="btn"
              style={{ padding: '4px 10px', fontSize: 12, color: 'var(--danger)' }}
              disabled={row.allowEndSession === '0'}
              onClick={() => end(row)} {...lockOperate}
            >
              End Session
            </button>
          )}
        />
      )}
    </>
  )
}

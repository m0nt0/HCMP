import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface RunningStatement {
  processId: string
  userName: string
  namespace: string
  queryRunType: string
  executionDuration: string
  sqlStatementId: number
  startTime: string
  childStatements: string
}

interface CachedQuery {
  statement: string
  sqlStatementId: number
  execCount: string
  avgTime: number
  totalTime: number
  stdDev: number
  userName: string
  timestamp: string
}

interface NamespaceRow {
  name: string
}

/// System Explorer / SQL — extensions beyond the query runner: currently-running statements
/// (any namespace, with Cancel) and the per-namespace statement cache with its runtime stats.
/// Both are plain INFORMATION_SCHEMA views under the hood (IMPHC.Portal.SqlAdmin) — confirmed live
/// this is exactly what the real portal's own Current Statements page queries.
export function SqlAdminPage() {
  const [tab, setTab] = useState<'running' | 'cache'>('running')
  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Explorer / SQL Activity</div>
      <h1 style={{ fontSize: 24, marginBottom: 6 }}>SQL Activity</h1>
      <div style={{ display: 'flex', gap: 8, marginBottom: 16 }}>
        <button className={tab === 'running' ? 'btn btn-primary' : 'btn'} onClick={() => setTab('running')}>
          Running Statements
        </button>
        <button className={tab === 'cache' ? 'btn btn-primary' : 'btn'} onClick={() => setTab('cache')}>
          Cached Queries
        </button>
      </div>
      {tab === 'running' ? <RunningTab /> : <CacheTab />}
    </>
  )
}

function RunningTab() {
  const lockOperate = useLock('IMPHC_Operate')
  const [rows, setRows] = useState<RunningStatement[] | null>(null)
  const [error, setError] = useState<string | null>(null)

  const load = () => {
    apiFetch<RunningStatement[]>('/sql/current-statements')
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])

  const cancel = async (row: RunningStatement) => {
    if (!confirm(`Cancel this query on process ${row.processId}?`)) return
    try {
      await apiFetch('/sql/current-statements/cancel', {
        method: 'POST',
        body: JSON.stringify({ processId: row.processId, sqlStatementId: row.sqlStatementId }),
      })
      load()
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      <div style={{ display: 'flex', justifyContent: 'flex-end', marginBottom: 10 }}>
        <button className="btn" onClick={load}>
          Refresh
        </button>
      </div>
      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {rows && (
        <DataTable
          columns={[
            { key: 'processId', label: 'Process', mono: true },
            { key: 'userName', label: 'User' },
            { key: 'namespace', label: 'Namespace' },
            { key: 'queryRunType', label: 'Type' },
            { key: 'executionDuration', label: 'Duration (s)' },
            { key: 'startTime', label: 'Started' },
          ]}
          rows={rows}
          rowKey={(r) => `${r.processId}-${r.sqlStatementId}`}
          renderActions={(row) => (
            <button className="btn" style={{ padding: '4px 10px', fontSize: 12, color: 'var(--danger)' }} onClick={() => cancel(row)} {...lockOperate}>
              Cancel
            </button>
          )}
        />
      )}
    </>
  )
}

function CacheTab() {
  const lockOperate = useLock('IMPHC_Operate')
  const [namespaces, setNamespaces] = useState<string[]>([])
  const [namespace, setNamespace] = useState('USER')
  const [rows, setRows] = useState<CachedQuery[] | null>(null)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    apiFetch<NamespaceRow[]>('/namespaces')
      .then((ns) => setNamespaces(ns.map((r) => r.name)))
      .catch(() => setNamespaces([]))
  }, [])

  const load = () => {
    apiFetch<CachedQuery[]>(`/sql/cached-queries?namespace=${encodeURIComponent(namespace)}`)
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [namespace]) // eslint-disable-line react-hooks/exhaustive-deps

  const purge = async () => {
    if (!confirm(`Purge the entire statement cache for ${namespace}? Queries will be recompiled on next use.`)) return
    try {
      await apiFetch('/sql/cached-queries/purge', { method: 'POST', body: JSON.stringify({ namespace }) })
      load()
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      <div style={{ display: 'flex', gap: 10, alignItems: 'flex-end', marginBottom: 14 }}>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
          <label style={{ fontSize: 11, color: 'var(--text-dim)' }}>Namespace</label>
          <select
            value={namespace}
            onChange={(e) => setNamespace(e.target.value)}
            style={{ fontSize: 13, background: 'var(--bg)', border: '1px solid var(--border-strong)', borderRadius: 8, padding: '7px 9px', color: 'var(--text)' }}
          >
            {namespaces.map((ns) => (
              <option key={ns} value={ns}>
                {ns}
              </option>
            ))}
          </select>
        </div>
        <button className="btn" onClick={load}>
          Refresh
        </button>
        <button className="btn" style={{ color: 'var(--danger)' }} onClick={purge} {...lockOperate}>
          Purge Cache
        </button>
      </div>
      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {rows && (
        <DataTable
          columns={[
            { key: 'statement', label: 'Statement', mono: true },
            { key: 'execCount', label: 'Executions' },
            { key: 'avgTime', label: 'Avg Time (s)' },
            { key: 'totalTime', label: 'Total Time (s)' },
            { key: 'userName', label: 'User' },
            { key: 'timestamp', label: 'Cached Since' },
          ]}
          rows={rows}
          rowKey={(r) => String(r.sqlStatementId)}
        />
      )}
    </>
  )
}

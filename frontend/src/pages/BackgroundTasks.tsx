import { useEffect, useState, type CSSProperties } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface BackgroundTask {
  id: string
  class: string
  displayType: string
  namespace: string
  pid: string
  runningState: string
  progressCurrent: number
  progressTotal: number
  progressUnits: string
  progressDetails: string
  startTime: string
  hasEnded: number
}

interface DatabaseOption {
  name: string
  directory: string
}

/// System Operations → Background Tasks. Compact/Defragment run as real async background jobs
/// through the same launcher the stock portal's wizards use (IMPHC.Portal.BackgroundTasks, which
/// calls %CSP.UI.System.BackgroundTask:RunTask directly — confirmed live, doc/plan.md M9);
/// Truncate runs synchronously, matching the real portal's own Truncate dialog.
export function BackgroundTasksPage() {
  const lockOperate = useLock('IMPHC_Operate')
  const [rows, setRows] = useState<BackgroundTask[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [databases, setDatabases] = useState<DatabaseOption[]>([])
  const [directory, setDirectory] = useState('')
  const [targetPercent, setTargetPercent] = useState('90')
  const [targetSize, setTargetSize] = useState('0')
  const [busy, setBusy] = useState<string | null>(null)
  const [result, setResult] = useState<string | null>(null)

  const load = () => {
    apiFetch<BackgroundTask[]>('/background-tasks')
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])
  useEffect(() => {
    apiFetch<DatabaseOption[]>('/databases').then((dbs) => {
      setDatabases(dbs)
      if (dbs[0]) setDirectory(dbs[0].directory)
    })
  }, [])

  const run = async (action: 'compact' | 'defragment' | 'truncate') => {
    if (!directory) return
    setBusy(action)
    setResult(null)
    try {
      const body =
        action === 'compact'
          ? { directory, targetPercent: Number(targetPercent) }
          : action === 'truncate'
            ? { directory, targetSize: Number(targetSize) }
            : { directory }
      const res = await apiFetch<Record<string, unknown>>(`/background-tasks/${action}`, {
        method: 'POST',
        body: JSON.stringify(body),
      })
      setResult(JSON.stringify(res))
      load()
    } catch (err) {
      setResult(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(null)
    }
  }

  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Operations / Background Tasks</div>
      <h1 style={{ fontSize: 24, marginBottom: 6 }}>Background Tasks</h1>
      <p style={{ margin: '0 0 16px', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>
        Database maintenance wizards (Compact/Defragment run in the background; Truncate runs immediately) plus a live
        view of running and recently-finished background jobs of any kind.
      </p>

      <div className="card" style={{ padding: 16, marginBottom: 16 }}>
        <div style={{ display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap' }}>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
            <label style={{ fontSize: 11, color: 'var(--text-dim)' }}>Database</label>
            <select value={directory} onChange={(e) => setDirectory(e.target.value)} style={inputStyle}>
              {databases.map((db) => (
                <option key={db.directory} value={db.directory}>
                  {db.name}
                </option>
              ))}
            </select>
          </div>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
            <label style={{ fontSize: 11, color: 'var(--text-dim)' }}>Compact target % free</label>
            <input value={targetPercent} onChange={(e) => setTargetPercent(e.target.value)} style={{ ...inputStyle, width: 80 }} />
          </div>
          <button className="btn btn-primary" disabled={busy !== null} onClick={() => run('compact')} {...lockOperate}>
            {busy === 'compact' ? 'Starting…' : 'Compact'}
          </button>
          <button className="btn" disabled={busy !== null} onClick={() => run('defragment')} {...lockOperate}>
            {busy === 'defragment' ? 'Starting…' : 'Defragment'}
          </button>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
            <label style={{ fontSize: 11, color: 'var(--text-dim)' }}>Truncate target size (MB)</label>
            <input value={targetSize} onChange={(e) => setTargetSize(e.target.value)} style={{ ...inputStyle, width: 100 }} />
          </div>
          <button className="btn" disabled={busy !== null} onClick={() => run('truncate')} {...lockOperate}>
            {busy === 'truncate' ? 'Running…' : 'Truncate'}
          </button>
        </div>
        {result && (
          <div style={{ marginTop: 10, fontSize: 12, color: 'var(--text-dim)', fontFamily: 'var(--mono)' }}>{result}</div>
        )}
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
            { key: 'displayType', label: 'Task' },
            { key: 'namespace', label: 'Namespace' },
            { key: 'pid', label: 'PID', mono: true },
            { key: 'runningState', label: 'State' },
            { key: 'progressCurrent', label: 'Progress' },
            { key: 'progressUnits', label: 'Units' },
            { key: 'startTime', label: 'Started' },
          ]}
          rows={rows}
          rowKey={(r) => r.id}
        />
      )}
    </>
  )
}

const inputStyle: CSSProperties = {
  fontFamily: 'var(--sans)',
  fontSize: 13,
  background: 'var(--bg)',
  border: '1px solid var(--border-strong)',
  borderRadius: 8,
  padding: '7px 9px',
  color: 'var(--text)',
}

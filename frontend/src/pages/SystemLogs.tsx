import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { apiFetch } from '../lib/apiClient'

interface LogFile {
  name: string
  size: string
  dateModified: string
}

interface LogContent {
  name: string
  size: number
  truncated: boolean
  content: string
}

/// System Operations → System Logs. No single real-portal page class covers this generically
/// (only %CSP.UI.Portal.ViewLog, which is specifically "View System Monitor Log") — this
/// generalizes the same tail-large-files behavior to every real log file under <mgr>
/// (IMPHC.Portal.SystemLogs, a fixed whitelist, never an arbitrary path).
export function SystemLogsPage() {
  const [files, setFiles] = useState<LogFile[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [viewing, setViewing] = useState<LogContent | null>(null)
  const [viewError, setViewError] = useState<string | null>(null)

  useEffect(() => {
    apiFetch<LogFile[]>('/system-logs')
      .then(setFiles)
      .catch((err: Error) => setError(err.message))
  }, [])

  const view = async (name: string) => {
    setViewError(null)
    try {
      setViewing(await apiFetch<LogContent>(`/system-logs/detail?name=${encodeURIComponent(name)}`))
    } catch (err) {
      setViewError(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>System Operations / System Logs</div>
      <h1 style={{ fontSize: 24, marginBottom: 16 }}>System Logs</h1>

      {error && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>{error}</span>
        </div>
      )}
      {!viewing && files && (
        <DataTable
          columns={[
            { key: 'name', label: 'File', mono: true },
            { key: 'size', label: 'Size (bytes)' },
            { key: 'dateModified', label: 'Last Modified' },
          ]}
          rows={files}
          rowKey={(r) => r.name}
          renderActions={(row) => (
            <button className="btn" style={{ padding: '4px 10px', fontSize: 12 }} onClick={() => view(row.name)}>
              View
            </button>
          )}
        />
      )}

      {viewing && (
        <>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10 }}>
            <div>
              <strong className="mono">{viewing.name}</strong>{' '}
              <span style={{ fontSize: 12, color: 'var(--text-dim)' }}>
                ({viewing.size} bytes{viewing.truncated ? ' — showing the last portion only' : ''})
              </span>
            </div>
            <button className="btn" onClick={() => setViewing(null)}>
              Back to list
            </button>
          </div>
          {viewError && (
            <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
              {viewError}
            </div>
          )}
          <pre
            className="card mono"
            style={{
              padding: 14,
              fontSize: 12,
              whiteSpace: 'pre-wrap',
              overflowWrap: 'anywhere',
              maxHeight: '70vh',
              overflow: 'auto',
              margin: 0,
            }}
          >
            {viewing.content}
          </pre>
        </>
      )}
    </>
  )
}

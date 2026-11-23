import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, RelTime, RowMenu } from '../components/ui'
import { apiFetch } from '../lib/apiClient'
import { ErrorBox, Loading } from './pageBits'
import { errText } from './pageUtil'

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

/// IRIS messages.log lines look like "11/22/26-10:00:00:000 (123) 2 text": severity 0 info, 1 warning, 2 severe, 3 fatal.
/// Other logs fall back to keywords. The level is also written out (WARN/SEVERE/FATAL) so colour is never the only signal.
function levelOf(line: string): '' | 'WARN' | 'SEVERE' | 'FATAL' {
  const m = /^\S+ \(\d+\) ([0-3]) /.exec(line)
  if (m) return (['', 'WARN', 'SEVERE', 'FATAL'] as const)[Number(m[1])]
  if (/\b(FATAL|PANIC)\b/i.test(line)) return 'FATAL'
  if (/\b(SEVERE|ERROR|FAILED)\b/i.test(line)) return 'SEVERE'
  if (/\bWARN(ING)?\b/i.test(line)) return 'WARN'
  return ''
}
const LEVEL_COLOR = { '': 'var(--text)', WARN: 'var(--warning)', SEVERE: 'var(--danger)', FATAL: 'var(--danger)' } as const

/// System Operations → System Logs. No single real-portal page class covers this generically
/// (only %CSP.UI.Portal.ViewLog, which is specifically "View System Monitor Log") — this
/// generalizes the same tail-large-files behavior to every real log file under <mgr>
/// (%ZHCMP.Portal.SystemLogs, a fixed whitelist, never an arbitrary path).
export function SystemLogsPage() {
  const [files, setFiles] = useState<LogFile[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [viewing, setViewing] = useState<LogContent | null>(null)

  useEffect(() => {
    apiFetch<LogFile[]>('/system-logs')
      .then(setFiles)
      .catch((err: Error) => setError(err.message))
  }, [])

  const view = async (name: string) => {
    setError(null)
    try {
      setViewing(await apiFetch<LogContent>(`/system-logs/detail?name=${encodeURIComponent(name)}`))
    } catch (err) {
      setError(errText(err))
    }
  }

  return (
    <>
      <PageHeader
        breadcrumb="System Operations / System Logs"
        title="System Logs"
        description={viewing ? 'Warnings and errors are marked and coloured.' : 'Log files of this instance; large files show their last portion.'}
        actions={
          viewing && (
            <button className="btn" onClick={() => setViewing(null)}>
              Back to list
            </button>
          )
        }
      />

      <ErrorBox text={error} />
      {!files && !error && <Loading />}
      {!viewing && files && (
        <DataTable
          columns={[
            {
              key: 'name',
              label: 'File',
              mono: true,
              render: (r) => (
                <button className="btn btn-ghost mono" style={{ padding: '0 8px', minHeight: 32, height: 32 }} onClick={() => view(r.name)}>
                  {r.name}
                </button>
              ),
              text: (r) => r.name,
            },
            { key: 'size', label: 'Size (bytes)', mono: true },
            { key: 'dateModified', label: 'Last modified', text: (r) => r.dateModified || 'never', render: (r) => <RelTime value={r.dateModified} /> },
          ]}
          rows={files}
          rowKey={(r) => r.name}
          renderActions={(row) => (
            <RowMenu label={`Actions for ${row.name}`}>
              <button role="menuitem" onClick={() => view(row.name)}>
                View
              </button>
            </RowMenu>
          )}
        />
      )}

      {viewing && (
        <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
          <div style={{ padding: '12px 16px', borderBottom: '1px solid var(--border)', fontSize: 14 }}>
            <strong className="mono">{viewing.name}</strong>{' '}
            <span className="dim">
              ({viewing.size} bytes{viewing.truncated ? ', showing the last portion only' : ''})
            </span>
          </div>
          <div
            className="mono"
            role="region"
            aria-label={`Contents of ${viewing.name}`}
            tabIndex={0}
            style={{ padding: '10px 16px', fontSize: 13, lineHeight: 1.55, maxHeight: '68vh', overflow: 'auto' }}
          >
            {viewing.content.split('\n').map((line, i) => {
              const lv = levelOf(line)
              return (
                <div key={i} style={{ display: 'flex', gap: 10, color: LEVEL_COLOR[lv], fontWeight: lv ? 500 : undefined, minHeight: '1.55em' }}>
                  <span aria-hidden={!lv} style={{ flex: 'none', width: 56, fontSize: 11, paddingTop: 2 }}>
                    {lv}
                  </span>
                  <span style={{ whiteSpace: 'pre-wrap', overflowWrap: 'anywhere', minWidth: 0 }}>{line}</span>
                </div>
              )
            })}
          </div>
        </div>
      )}
    </>
  )
}

import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, RelTime, StatusPill, type Tone } from '../components/ui'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { Confirm, ErrorBox, Field, H2, Loading, type Ask } from './pageBits'
import { errText } from './pageUtil'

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

const stateTone = (s: string): Tone => (/run/i.test(s) ? 'success' : /error|fail|abort/i.test(s) ? 'danger' : 'neutral')

/// System Operations → Background Tasks. Compact/Defragment run as real async background jobs
/// through the same launcher the stock portal's wizards use (%ZHCMP.Portal.BackgroundTasks, which
/// calls %CSP.UI.System.BackgroundTask:RunTask directly — confirmed live, doc/plan.md M9);
/// Truncate runs synchronously, matching the real portal's own Truncate dialog.
export function BackgroundTasksPage() {
  const lockOperate = useLock('HCMP_Operate')
  const [rows, setRows] = useState<BackgroundTask[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [databases, setDatabases] = useState<DatabaseOption[]>([])
  const [directory, setDirectory] = useState('')
  const [targetPercent, setTargetPercent] = useState('90')
  const [targetSize, setTargetSize] = useState('0')
  const [busy, setBusy] = useState<string | null>(null)
  const [result, setResult] = useState<{ text: string; bad: boolean } | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)

  const load = () => {
    apiFetch<BackgroundTask[]>('/background-tasks')
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])
  useEffect(() => {
    apiFetch<DatabaseOption[]>('/databases')
      .then((dbs) => {
        setDatabases(dbs)
        if (dbs[0]) setDirectory(dbs[0].directory)
      })
      .catch((e) => setError(errText(e)))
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
      setResult({ text: JSON.stringify(res), bad: false })
      load()
    } catch (err) {
      setResult({ text: errText(err), bad: true })
    } finally {
      setBusy(null)
    }
  }

  const dbName = databases.find((d) => d.directory === directory)?.name ?? directory
  const truncate = () =>
    setAsk({
      title: `Truncate ${dbName}?`,
      body: <>Free space at the end of <span className="mono">{dbName}</span> is returned to the file system, shrinking it toward {targetSize} MB. This runs now and the database is busy while it does.</>,
      label: 'Truncate',
      run: () => run('truncate'),
    })

  return (
    <>
      <PageHeader
        breadcrumb="System Operations / Background Tasks"
        title="Background Tasks"
        description="Database maintenance (compact, defragment, truncate) and a live view of background jobs."
        actions={
          <button className="btn" onClick={load}>
            Refresh
          </button>
        }
      />

      <form className="card" style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 14 }} onSubmit={(e) => e.preventDefault()}>
        <H2>Maintain a database</H2>
        <div style={{ display: 'flex', gap: 14, alignItems: 'flex-end', flexWrap: 'wrap' }}>
          <Field label="Database" id="bt-db" grow>
            <select id="bt-db" className="input" value={directory} onChange={(e) => setDirectory(e.target.value)}>
              {databases.map((db) => (
                <option key={db.directory} value={db.directory}>
                  {db.name}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Compact: target % free" id="bt-pct">
            <input id="bt-pct" className="input mono" inputMode="numeric" style={{ width: 120 }} value={targetPercent} onChange={(e) => setTargetPercent(e.target.value)} />
          </Field>
          <Field label="Truncate: target size (MB)" id="bt-size">
            <input id="bt-size" className="input mono" inputMode="numeric" style={{ width: 140 }} value={targetSize} onChange={(e) => setTargetSize(e.target.value)} />
          </Field>
        </div>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <button className="btn btn-primary" disabled={busy !== null} onClick={() => run('compact')} {...lockOperate}>
            {busy === 'compact' ? 'Starting…' : 'Compact'}
          </button>
          <button className="btn" disabled={busy !== null} onClick={() => run('defragment')} {...lockOperate}>
            {busy === 'defragment' ? 'Starting…' : 'Defragment'}
          </button>
          <button className="btn btn-danger" disabled={busy !== null} onClick={truncate} {...lockOperate}>
            {busy === 'truncate' ? 'Running…' : 'Truncate…'}
          </button>
        </div>
        {result && (result.bad ? <ErrorBox text={result.text} /> : <div className="mono dim" role="status" style={{ fontSize: 13, overflowWrap: 'anywhere' }}>{result.text}</div>)}
      </form>

      <ErrorBox text={error} />
      {!rows && !error && <Loading />}
      {rows && (
        <DataTable
          columns={[
            { key: 'displayType', label: 'Task' },
            { key: 'namespace', label: 'Namespace', mono: true },
            { key: 'pid', label: 'PID', mono: true },
            { key: 'runningState', label: 'State', render: (r) => <StatusPill tone={stateTone(r.runningState)}>{r.runningState || '—'}</StatusPill> },
            { key: 'progressCurrent', label: 'Progress', mono: true },
            { key: 'progressUnits', label: 'Units' },
            { key: 'startTime', label: 'Started', render: (r) => <RelTime value={r.startTime} /> },
          ]}
          rows={rows}
          rowKey={(r) => r.id}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}

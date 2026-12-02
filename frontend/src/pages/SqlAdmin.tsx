import { useEffect, useRef, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, RelTime, RowMenu } from '../components/ui'
import { Confirm, ErrorBox, Field, Loading, Tabs, type Ask } from './pageBits'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'
import { useAutoRefresh } from '../lib/useAutoRefresh'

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
/// Both are plain INFORMATION_SCHEMA views under the hood (%ZHCMP.Portal.SqlAdmin) — confirmed live
/// this is exactly what the real portal's own Current Statements page queries.
export function SqlAdminPage() {
  const [tab, setTab] = useState<'running' | 'cache'>('running')
  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / SQL Activity"
        title="SQL Activity"
        description="Statements running right now (refreshed every 10 seconds), and the statement cache of each namespace."
        actions={
          <Tabs
            value={tab}
            onChange={setTab}
            items={[
              ['running', 'Running statements'],
              ['cache', 'Cached queries'],
            ]}
          />
        }
      />
      {tab === 'running' ? <RunningTab /> : <CacheTab />}
    </>
  )
}

function RunningTab() {
  const lockOperate = useLock('HCMP_Operate')
  const [rows, setRows] = useState<RunningStatement[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)
  const askOpen = useRef(false)
  askOpen.current = !!ask

  const load = () => {
    apiFetch<RunningStatement[]>('/sql/current-statements')
      .then((r) => {
        setRows(r)
        setError(null)
      })
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])
  useAutoRefresh(load, () => askOpen.current, 10000)

  const cancel = (row: RunningStatement) =>
    setAsk({
      title: 'Cancel this query?',
      body: <>The statement running on process <span className="mono">{row.processId}</span> is stopped and its caller receives an error.</>,
      label: 'Cancel query',
      run: async () => {
        await apiFetch('/sql/current-statements/cancel', {
          method: 'POST',
          body: JSON.stringify({ processId: row.processId, sqlStatementId: row.sqlStatementId }),
        })
        load()
      },
    })

  return (
    <>
      <div>
        <button className="btn" onClick={load}>
          Refresh
        </button>
      </div>
      <ErrorBox text={error} />
      {!rows && !error && <Loading />}
      {rows && (
        <DataTable
          columns={[
            { key: 'processId', label: 'Process', mono: true },
            { key: 'userName', label: 'User' },
            { key: 'namespace', label: 'Namespace', mono: true },
            { key: 'queryRunType', label: 'Type' },
            { key: 'executionDuration', label: 'Duration (s)', mono: true },
            { key: 'startTime', label: 'Started', text: (r) => r.startTime || 'never', render: (r) => <RelTime value={r.startTime} /> },
          ]}
          rows={rows}
          rowKey={(r) => `${r.processId}-${r.sqlStatementId}`}
          renderActions={(row) => (
            <RowMenu label={`Actions for process ${row.processId}`}>
              <button role="menuitem" className="menu-danger" onClick={() => cancel(row)} {...lockOperate}>
                Cancel query…
              </button>
            </RowMenu>
          )}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}

function CacheTab() {
  const lockOperate = useLock('HCMP_Operate')
  const [namespaces, setNamespaces] = useState<string[]>([])
  const [namespace, setNamespace] = useState('USER')
  const [rows, setRows] = useState<CachedQuery[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)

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

  const purge = () =>
    setAsk({
      title: `Purge the statement cache of ${namespace}?`,
      body: 'Every cached query in this namespace is discarded and recompiled on next use, so the first runs are slower. Statement statistics are lost.',
      label: 'Purge cache',
      run: async () => {
        await apiFetch('/sql/cached-queries/purge', { method: 'POST', body: JSON.stringify({ namespace }) })
        load()
      },
    })

  return (
    <>
      <div style={{ display: 'flex', gap: 10, alignItems: 'flex-end', flexWrap: 'wrap' }}>
        <Field label="Namespace" id="cache-ns">
          <select id="cache-ns" className="input mono" value={namespace} onChange={(e) => setNamespace(e.target.value)}>
            {namespaces.map((ns) => (
              <option key={ns} value={ns}>
                {ns}
              </option>
            ))}
          </select>
        </Field>
        <button className="btn" onClick={load}>
          Refresh
        </button>
        <button className="btn btn-danger" onClick={purge} {...lockOperate}>
          Purge cache…
        </button>
      </div>
      <ErrorBox text={error} />
      {!rows && !error && <Loading />}
      {rows && (
        <DataTable
          columns={[
            { key: 'statement', label: 'Statement', mono: true },
            { key: 'execCount', label: 'Executions', mono: true },
            { key: 'avgTime', label: 'Avg time (s)', mono: true },
            { key: 'totalTime', label: 'Total time (s)', mono: true },
            { key: 'userName', label: 'User' },
            { key: 'timestamp', label: 'Cached since', text: (r) => r.timestamp || 'never', render: (r) => <RelTime value={r.timestamp} /> },
          ]}
          rows={rows}
          rowKey={(r) => String(r.sqlStatementId)}
        />
      )}
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}

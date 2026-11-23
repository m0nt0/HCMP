import { useState, type ReactNode } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, RelTime, StatusPill } from '../components/ui'
import { ErrorBox, Loading } from './pageBits'
import { useApi, WithNs } from './interopBits'

const bar = { display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginBottom: 12 } as const

/// Small read-only list page: namespace picker, refresh (+ optional auto-refresh), one DataTable.
function ListPage<T extends object>({ crumb, title, description, ns, picker, path, auto, children }: {
  crumb: string
  title: string
  description: string
  ns: string
  picker: ReactNode
  path: string
  auto?: boolean
  children: (rows: T[]) => ReactNode
}) {
  const [live, setLive] = useState(!!auto)
  const list = useApi<T[]>(ns ? `/interop/${encodeURIComponent(ns)}/${path}` : null, live ? 5000 : undefined)
  return (
    <>
      <PageHeader breadcrumb={`Interoperability / ${crumb}`} title={title} description={description} />
      <div style={bar}>
        {picker}
        <button className="btn" onClick={list.reload}>
          Refresh
        </button>
        {auto && (
          <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
            <input type="checkbox" checked={live} onChange={(e) => setLive(e.target.checked)} />
            Auto-refresh (5 s)
          </label>
        )}
      </div>
      <ErrorBox text={list.error} />
      {!list.data && !list.error && <Loading />}
      {list.data && children(list.data)}
    </>
  )
}

interface Queue {
  name: string
  count: number
  created: string
}

export function InteropQueuesPage() {
  return (
    <WithNs>
      {(ns, picker) => (
        <ListPage<Queue> crumb="Queues" title="Queues" description="Interoperability message queues and how many messages wait in each." ns={ns} picker={picker} path="queues" auto>
          {(rows) => (
            <DataTable
              columns={[
                { key: 'name', label: 'Queue', mono: true },
                { key: 'count', label: 'Messages', render: (q) => <StatusPill tone={q.count > 0 ? 'warning' : 'neutral'}>{q.count}</StatusPill>, text: (q) => String(q.count) },
                { key: 'created', label: 'Created', render: (q) => <RelTime value={q.created} />, text: (q) => q.created },
              ]}
              rows={rows}
              rowKey={(q) => q.name}
            />
          )}
        </ListPage>
      )}
    </WithNs>
  )
}

interface Job {
  job: string
  configName: string
  mode: string
  status: string
  detail: string
  activeMessage: string
  state: string
}

export function InteropJobsPage() {
  return (
    <WithNs>
      {(ns, picker) => (
        <ListPage<Job> crumb="Jobs" title="Jobs" description="Interoperability jobs currently running in the namespace." ns={ns} picker={picker} path="jobs" auto>
          {(rows) => (
            <DataTable
              columns={[
                { key: 'job', label: 'Job', mono: true },
                { key: 'configName', label: 'Item', mono: true },
                { key: 'status', label: 'Status' },
                { key: 'state', label: 'State', render: (j) => <StatusPill tone={j.state === 'Alive' ? 'success' : 'danger'}>{j.state}</StatusPill>, text: (j) => j.state },
                { key: 'mode', label: 'Mode' },
                { key: 'activeMessage', label: 'Active message', mono: true },
                { key: 'detail', label: 'Detail', mono: true },
              ]}
              rows={rows}
              rowKey={(j) => j.job}
            />
          )}
        </ListPage>
      )}
    </WithNs>
  )
}

interface Def {
  name: string
  lastModified: string
  description: string
}

const defColumns = [
  { key: 'name' as const, label: 'Name', mono: true },
  { key: 'lastModified' as const, label: 'Last modified', render: (d: Def) => <RelTime value={d.lastModified} />, text: (d: Def) => d.lastModified },
  { key: 'description' as const, label: 'Description' },
]

export function InteropRulesPage() {
  return (
    <WithNs>
      {(ns, picker) => (
        <ListPage<Def> crumb="Business Rules" title="Business Rules" description="Business rule definitions of the namespace (read-only; the rule editor comes in a later phase)." ns={ns} picker={picker} path="rules">
          {(rows) => <DataTable columns={defColumns} rows={rows} rowKey={(d) => d.name} />}
        </ListPage>
      )}
    </WithNs>
  )
}

export function InteropDTLsPage() {
  return (
    <WithNs>
      {(ns, picker) => (
        <ListPage<Def> crumb="Data Transformations" title="Data Transformations" description="Data transformations (DTL) of the namespace (read-only; the DTL editor comes in a later phase)." ns={ns} picker={picker} path="dtls">
          {(rows) => <DataTable columns={defColumns} rows={rows} rowKey={(d) => d.name} />}
        </ListPage>
      )}
    </WithNs>
  )
}

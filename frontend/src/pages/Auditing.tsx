import { useEffect, useState } from 'react'
import { DataTable } from '../components/DataTable'
import { PageHeader, RowMenu, StatusPill } from '../components/ui'
import { Confirm, ErrorBox, Field, Loading, Tabs, type Ask } from './pageBits'
import { errText, isYes } from './pageUtil'
import { Modal } from '../components/Modal'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface EventRow {
  source: string
  type: string
  name: string
  description: string
  enabled: number
}

interface LogRow {
  utcTimeStamp: string
  systemId: string
  auditIndex: string
  eventSource: string
  eventType: string
  event: string
  username: string
  clientIPAddress: string
  namespace: string
  description: string
}

/// Security → Auditing. Two real portal pages folded into one: "Edit Auditing" (which events get
/// audited — a fixed catalog, enable/disable only, no create/delete) and "Audit Log Viewer" (read
/// the recorded events, filterable — server-side filtering here since the log can be large, unlike
/// every other table in the app which filters client-side via DataTable).
export function AuditingPage() {
  const [tab, setTab] = useState<'events' | 'log'>('log')
  return (
    <>
      <PageHeader
        breadcrumb="Security / Auditing"
        title="Auditing"
        description="Read the recorded audit events, and choose which events get audited."
        actions={
          <Tabs
            value={tab}
            onChange={setTab}
            items={[
              ['log', 'Audit log'],
              ['events', 'Audited events'],
            ]}
          />
        }
      />
      {tab === 'log' ? <LogViewer /> : <EventsEditor />}
    </>
  )
}

function EventsEditor() {
  const lockSecurity = useLock('IMPHC_Security')
  const [rows, setRows] = useState<EventRow[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [ask, setAsk] = useState<Ask | null>(null)

  const load = () => {
    apiFetch<EventRow[]>('/audit/events')
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])

  const toggle = (row: EventRow) => {
    const params = new URLSearchParams({ source: row.source, type: row.type, name: row.name })
    const run = async () => {
      await apiFetch(`/audit/events/detail?${params}`, {
        method: 'PUT',
        body: JSON.stringify({ Enabled: row.enabled ? 0 : 1 }),
      })
      load()
    }
    if (row.enabled)
      setAsk({
        title: `Stop auditing ${row.source}/${row.type}/${row.name}?`,
        body: 'This event will no longer be written to the audit log, so activity of this kind goes unrecorded until you enable it again.',
        label: 'Disable auditing',
        run,
      })
    else run().catch((err) => setError(errText(err)))
  }

  if (error) return <ErrorBox text={error} />
  if (!rows) return <Loading />

  return (
    <>
      <DataTable
        columns={[
          { key: 'source', label: 'Source', mono: true },
          { key: 'type', label: 'Type', mono: true },
          { key: 'name', label: 'Event', mono: true },
          { key: 'description', label: 'Description' },
          {
            key: 'enabled',
            label: 'Audited',
            text: (r) => (isYes(r.enabled) ? 'Audited' : 'Not audited'),
            render: (r) => <StatusPill tone={isYes(r.enabled) ? 'success' : 'neutral'}>{isYes(r.enabled) ? 'Audited' : 'Not audited'}</StatusPill>,
          },
        ]}
        rows={rows}
        rowKey={(r) => `${r.source}/${r.type}/${r.name}`}
        renderActions={(row) => (
          <RowMenu label={`Actions for ${row.name}`}>
            <button role="menuitem" className={row.enabled ? 'menu-danger' : undefined} onClick={() => toggle(row)} {...lockSecurity}>
              {row.enabled ? 'Disable auditing…' : 'Enable auditing'}
            </button>
          </RowMenu>
        )}
      />
      {ask && <Confirm ask={ask} onClose={() => setAsk(null)} />}
    </>
  )
}

function LogViewer() {
  const [rows, setRows] = useState<LogRow[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [detail, setDetail] = useState<Record<string, unknown> | null>(null)
  const [filters, setFilters] = useState({ username: '', source: '', type: '', event: '', limit: '200' })

  const load = () => {
    const params = new URLSearchParams(Object.entries(filters).filter(([, v]) => v))
    apiFetch<LogRow[]>(`/audit/log?${params}`)
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, []) // eslint-disable-line react-hooks/exhaustive-deps

  const openDetail = async (row: LogRow) => {
    const params = new URLSearchParams({ utcTimeStamp: row.utcTimeStamp, systemId: row.systemId, auditIndex: row.auditIndex })
    try {
      setDetail(await apiFetch(`/audit/log/detail?${params}`))
    } catch (err) {
      setError(errText(err))
    }
  }

  return (
    <>
      <form
        className="card"
        style={{ padding: 16, display: 'flex', gap: 12, flexWrap: 'wrap', alignItems: 'flex-end' }}
        onSubmit={(e) => {
          e.preventDefault()
          setError(null)
          load()
        }}
      >
        {(
          [
            ['username', 'Username'],
            ['source', 'Event source'],
            ['type', 'Event type'],
            ['event', 'Event'],
            ['limit', 'Limit'],
          ] as const
        ).map(([k, label]) => (
          <Field key={k} label={label} id={`aud-${k}`}>
            <input id={`aud-${k}`} className="input" style={{ width: k === 'limit' ? 100 : 160 }} value={filters[k]} onChange={(e) => setFilters((f) => ({ ...f, [k]: e.target.value }))} />
          </Field>
        ))}
        <button type="submit" className="btn btn-primary">
          Search
        </button>
      </form>

      <ErrorBox text={error} />
      {!rows && !error && <Loading />}
      {rows && (
        <DataTable
          columns={[
            {
              key: 'utcTimeStamp',
              label: 'Timestamp (UTC)',
              mono: true,
              text: (r) => r.utcTimeStamp,
              render: (r) => (
                <button className="btn btn-ghost mono" style={{ padding: '0 8px', minHeight: 32, height: 32 }} onClick={() => openDetail(r)}>
                  {r.utcTimeStamp}
                </button>
              ),
            },
            { key: 'eventSource', label: 'Source', mono: true },
            { key: 'eventType', label: 'Type', mono: true },
            { key: 'event', label: 'Event', mono: true },
            { key: 'username', label: 'User' },
            { key: 'namespace', label: 'Namespace', mono: true },
            { key: 'clientIPAddress', label: 'Client IP', mono: true },
          ]}
          rows={rows}
          rowKey={(r) => `${r.systemId}/${r.auditIndex}`}
          renderActions={(row) => (
            <RowMenu label={`Actions for event ${row.auditIndex}`}>
              <button role="menuitem" onClick={() => openDetail(row)}>
                Details
              </button>
            </RowMenu>
          )}
        />
      )}

      {detail && (
        <Modal title="Audit event detail" onClose={() => setDetail(null)}>
          <dl style={{ display: 'grid', gridTemplateColumns: 'auto 1fr', gap: '6px 16px', fontSize: 14, margin: 0 }}>
            {Object.entries(detail).map(([k, v]) => (
              <div key={k} style={{ display: 'contents' }}>
                <dt className="dim">{k}</dt>
                <dd className="mono" style={{ margin: 0, minWidth: 0, overflowWrap: 'anywhere', whiteSpace: 'pre-wrap' }}>
                  {v === null || v === '' ? '—' : typeof v === 'object' ? JSON.stringify(v) : String(v)}
                </dd>
              </div>
            ))}
          </dl>
        </Modal>
      )}
    </>
  )
}

import { useEffect, useState, type CSSProperties } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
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
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>Security / Auditing</div>
      <h1 style={{ fontSize: 24, marginBottom: 6 }}>Auditing</h1>
      <div style={{ display: 'flex', gap: 8, marginBottom: 16 }}>
        <button className={tab === 'log' ? 'btn btn-primary' : 'btn'} onClick={() => setTab('log')}>
          Audit Log
        </button>
        <button className={tab === 'events' ? 'btn btn-primary' : 'btn'} onClick={() => setTab('events')}>
          Audited Events
        </button>
      </div>
      {tab === 'log' ? <LogViewer /> : <EventsEditor />}
    </>
  )
}

function EventsEditor() {
  const lockSecurity = useLock('IMPHC_Security')
  const [rows, setRows] = useState<EventRow[] | null>(null)
  const [error, setError] = useState<string | null>(null)

  const load = () => {
    apiFetch<EventRow[]>('/audit/events')
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [])

  const toggle = async (row: EventRow) => {
    const params = new URLSearchParams({ source: row.source, type: row.type, name: row.name })
    try {
      await apiFetch(`/audit/events/detail?${params}`, {
        method: 'PUT',
        body: JSON.stringify({ Enabled: row.enabled ? 0 : 1 }),
      })
      load()
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  if (error) {
    return (
      <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
        <InfoIcon />
        <span>{error}</span>
      </div>
    )
  }
  if (!rows) {
    return (
      <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
        Loading…
      </div>
    )
  }

  return (
    <DataTable
      columns={[
        { key: 'source', label: 'Source' },
        { key: 'type', label: 'Type' },
        { key: 'name', label: 'Event' },
        { key: 'description', label: 'Description' },
        { key: 'enabled', label: 'Audited' },
      ]}
      rows={rows}
      rowKey={(r) => `${r.source}/${r.type}/${r.name}`}
      renderActions={(row) => (
        <button className="btn" style={{ padding: '4px 10px', fontSize: 12 }} onClick={() => toggle(row)} {...lockSecurity}>
          {row.enabled ? 'Disable' : 'Enable'}
        </button>
      )}
    />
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
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      <div className="card" style={{ padding: 14, marginBottom: 14, display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'flex-end' }}>
        <FilterField label="Username" value={filters.username} onChange={(v) => setFilters((f) => ({ ...f, username: v }))} />
        <FilterField label="Event Source" value={filters.source} onChange={(v) => setFilters((f) => ({ ...f, source: v }))} />
        <FilterField label="Event Type" value={filters.type} onChange={(v) => setFilters((f) => ({ ...f, type: v }))} />
        <FilterField label="Event" value={filters.event} onChange={(v) => setFilters((f) => ({ ...f, event: v }))} />
        <FilterField label="Limit" value={filters.limit} onChange={(v) => setFilters((f) => ({ ...f, limit: v }))} />
        <button className="btn btn-primary" onClick={load}>
          Search
        </button>
      </div>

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
            { key: 'utcTimeStamp', label: 'Timestamp (UTC)', mono: true },
            { key: 'eventSource', label: 'Source' },
            { key: 'eventType', label: 'Type' },
            { key: 'event', label: 'Event' },
            { key: 'username', label: 'User' },
            { key: 'namespace', label: 'Namespace' },
            { key: 'clientIPAddress', label: 'Client IP' },
          ]}
          rows={rows}
          rowKey={(r) => `${r.systemId}/${r.auditIndex}`}
          renderActions={(row) => (
            <button className="btn" style={{ padding: '4px 10px', fontSize: 12 }} onClick={() => openDetail(row)}>
              Details
            </button>
          )}
        />
      )}

      {detail && (
        <Modal title="Audit Event Detail" onClose={() => setDetail(null)}>
          <pre style={{ fontSize: 12, whiteSpace: 'pre-wrap', fontFamily: 'var(--mono)', margin: 0 }}>
            {JSON.stringify(detail, null, 2)}
          </pre>
        </Modal>
      )}
    </>
  )
}

function FilterField({ label, value, onChange }: { label: string; value: string; onChange: (v: string) => void }) {
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
      <label style={{ fontSize: 11, color: 'var(--text-dim)' }}>{label}</label>
      <input value={value} onChange={(e) => onChange(e.target.value)} style={inputStyle} />
    </div>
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
  width: 160,
}

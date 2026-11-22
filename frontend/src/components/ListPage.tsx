import { useEffect, useState } from 'react'
import { apiFetch } from '../lib/apiClient'
import { type Column, DataTable } from './DataTable'
import { InfoIcon } from './icons'

type State<T> = { status: 'loading' } | { status: 'error'; error: string } | { status: 'ready'; rows: T[] }

/// Generic read-only list page: fetches `apiPath` (expects a JSON array) and renders it as a
/// table. Every M1/M2 portal-parity area (Namespaces, Users, Roles, Resources, Applications,
/// SSL/TLS Configs, Databases, Processes, Task Manager) already has a working REST endpoint —
/// this is the same table pattern the UI mockup's Namespaces page prototyped, generalized so
/// each area is a thin config rather than a bespoke page. Create/edit forms are a follow-up.
export function ListPage<T extends object>({
  breadcrumb,
  title,
  description,
  apiPath,
  columns,
  rowKey,
}: {
  breadcrumb: string
  title: string
  description?: string
  apiPath: string
  columns: Column<T>[]
  rowKey: (row: T) => string
}) {
  const [state, setState] = useState<State<T>>({ status: 'loading' })

  useEffect(() => {
    let cancelled = false
    setState({ status: 'loading' })
    apiFetch<T[]>(apiPath)
      .then((rows) => {
        if (!cancelled) setState({ status: 'ready', rows })
      })
      .catch((err: Error) => {
        if (!cancelled) setState({ status: 'error', error: err.message })
      })
    return () => {
      cancelled = true
    }
  }, [apiPath])

  return (
    <>
      <div>
        <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>{breadcrumb}</div>
        <h1 style={{ fontSize: 24 }}>{title}</h1>
        {description && (
          <p style={{ margin: '6px 0 0', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>{description}</p>
        )}
      </div>

      {state.status === 'loading' && (
        <div className="card" style={{ padding: 18, color: 'var(--text-dim)', fontSize: 13 }}>
          Loading…
        </div>
      )}
      {state.status === 'error' && (
        <div className="callout" style={{ background: 'var(--danger-soft)', color: 'var(--danger)' }}>
          <InfoIcon />
          <span>Could not reach the IMPHC API: {state.error}</span>
        </div>
      )}
      {state.status === 'ready' && <DataTable columns={columns} rows={state.rows} rowKey={rowKey} />}
    </>
  )
}

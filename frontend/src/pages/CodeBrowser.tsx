import { useEffect, useState, type CSSProperties } from 'react'
import { DataTable } from '../components/DataTable'
import { InfoIcon } from '../components/icons'
import { Modal } from '../components/Modal'
import { useLock } from '../lib/authz'
import { apiFetch } from '../lib/apiClient'

interface Item {
  name: string
  size: string
  date: string
}

interface NamespaceRow {
  name: string
}

/// Shared shell for System Explorer's Classes and Routines browsers — same
/// %Library.RoutineMgr:StudioOpenDialog mechanism underneath (IMPHC.Portal.Classes/Routines),
/// same namespace+filter+list+view-source+delete interaction, differing only in API base and copy.
function CodeBrowserPage({ area, apiBase, breadcrumb, title, description }: {
  area: string
  apiBase: string
  breadcrumb: string
  title: string
  description: string
}) {
  const lockOperate = useLock('IMPHC_Operate')
  const [namespaces, setNamespaces] = useState<string[]>([])
  const [namespace, setNamespace] = useState('USER')
  const [filter, setFilter] = useState('')
  const [rows, setRows] = useState<Item[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [source, setSource] = useState<{ name: string; text: string } | null>(null)

  useEffect(() => {
    apiFetch<NamespaceRow[]>('/namespaces')
      .then((ns) => setNamespaces(ns.map((r) => r.name)))
      .catch(() => setNamespaces([]))
  }, [])

  const load = () => {
    setError(null)
    const params = new URLSearchParams({ namespace, filter })
    apiFetch<Item[]>(`${apiBase}?${params}`)
      .then(setRows)
      .catch((err: Error) => setError(err.message))
  }
  useEffect(load, [namespace]) // eslint-disable-line react-hooks/exhaustive-deps

  const viewSource = async (row: Item) => {
    try {
      const params = new URLSearchParams({ namespace, name: row.name })
      const res = await apiFetch<{ name: string; source: string }>(`${apiBase}/detail?${params}`)
      setSource({ name: res.name, text: res.source })
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  const remove = async (row: Item) => {
    if (!confirm(`Delete "${row.name}" from ${namespace}? This cannot be undone.`)) return
    try {
      const params = new URLSearchParams({ namespace, name: row.name })
      await apiFetch(`${apiBase}/detail?${params}`, { method: 'DELETE' })
      load()
    } catch (err) {
      alert(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      <div style={{ fontSize: 11, color: 'var(--text-faint)', marginBottom: 6 }}>{breadcrumb}</div>
      <h1 style={{ fontSize: 24, marginBottom: 6 }}>{title}</h1>
      <p style={{ margin: '0 0 16px', fontSize: 13, color: 'var(--text-dim)', maxWidth: 640 }}>{description}</p>

      <div className="card" style={{ padding: 14, marginBottom: 14, display: 'flex', gap: 10, alignItems: 'flex-end' }}>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
          <label style={{ fontSize: 11, color: 'var(--text-dim)' }}>Namespace</label>
          <select value={namespace} onChange={(e) => setNamespace(e.target.value)} style={inputStyle}>
            {namespaces.map((ns) => (
              <option key={ns} value={ns}>
                {ns}
              </option>
            ))}
          </select>
        </div>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
          <label style={{ fontSize: 11, color: 'var(--text-dim)' }}>
            Filter {namespace === '%SYS' && <span style={{ color: 'var(--text-faint)' }}>(required in %SYS — too many to list)</span>}
          </label>
          <input value={filter} onChange={(e) => setFilter(e.target.value)} placeholder={`e.g. MyApp.${area}`} style={{ ...inputStyle, width: 260 }} />
        </div>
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
      {rows && (
        <DataTable
          columns={[
            { key: 'name', label: 'Name', mono: true },
            { key: 'size', label: 'Size (bytes)' },
            { key: 'date', label: 'Last Modified' },
          ]}
          rows={rows}
          rowKey={(r) => r.name}
          renderActions={(row) => (
            <>
              <button className="btn" style={{ padding: '4px 10px', fontSize: 12, marginRight: 6 }} onClick={() => viewSource(row)}>
                View Source
              </button>
              <button className="btn" style={{ padding: '4px 10px', fontSize: 12, color: 'var(--danger)' }} onClick={() => remove(row)} {...lockOperate}>
                Delete
              </button>
            </>
          )}
        />
      )}

      {source && (
        <Modal title={source.name} onClose={() => setSource(null)}>
          <pre
            style={{
              fontSize: 12,
              whiteSpace: 'pre-wrap',
              fontFamily: 'var(--mono)',
              margin: 0,
              maxHeight: '60vh',
              overflow: 'auto',
            }}
          >
            {source.text}
          </pre>
        </Modal>
      )}
    </>
  )
}

export function ClassesPage() {
  return (
    <CodeBrowserPage
      area="Classes"
      apiBase="/classes"
      breadcrumb="System Explorer / Classes"
      title="Classes"
      description="Browse compiled classes by namespace. Same Studio Open-dialog mechanism the real portal's Classes page uses."
    />
  )
}

export function RoutinesPage() {
  return (
    <CodeBrowserPage
      area="Routines"
      apiBase="/routines"
      breadcrumb="System Explorer / Routines"
      title="Routines"
      description="Browse .mac/.int/.inc routines by namespace (includes classes' generated .int code)."
    />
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
